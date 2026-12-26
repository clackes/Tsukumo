// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import UniformTypeIdentifiers

// MARK: Themes, custom icons and profiles (phase 5)

extension DockModule {
  /// Posted when the dock's settings change, also from the dock's menus or a profile
  /// switch, so an open Settings window shows them.
  static let preferencesChanged = Notification.Name("dev.local.tsukumo.dock.preferencesChanged")
  static let profilesKey = "profiles"

  // MARK: Window previews

  /// Previews follow the pointer on the bar; the tile's title steps aside while they show.
  func installPreviews(on bar: DockBarController) {
    bar.view.onHoverTile = { [weak self] tile, rect in self?.previews.hover(tile, anchor: rect) }
    // DockFix's "Scroll up to reveal windows": the app's windows in App Exposé.
    bar.view.onScrollUp = { [weak self] tile in
      guard let self, self.preferences.scrollShowsWindows, let bundleID = tile.bundleID else { return }
      self.previews.hide()
      self.perform(.showAllWindows, bundleID: bundleID)
    }
    previews.onVisibilityChange = { [weak bar] showing in bar?.view.suppressesTitle = showing }
    configurePreviews()
  }

  func configurePreviews() {
    previews.edge = preferences.edge
    previews.isEnabled = preferences.showsPreviews
    previews.delay = .milliseconds(Int((preferences.previewDelay * 1000).rounded()))
    previews.controls = preferences.previewControls
    if !preferences.showsPreviews { previews.hide() }
  }

  // MARK: Themes

  /// Saves the bar's look as a theme file where the user chooses.
  func exportTheme() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = "Dock Theme.json"
    panel.prompt = String(localized: "Save Theme")
    NSApp.activate()
    guard panel.runModal() == .OK, let url = panel.url else { return }
    let file = DockThemeFile(name: url.deletingPathExtension().lastPathComponent, look: preferences.look)
    try? file.encoded().write(to: url, options: .atomic)
  }

  /// Reads a theme file the user chooses. Returns the look, or nil if the user
  /// cancelled; throws if the file is not a theme.
  func chooseTheme() throws -> DockLook? {
    guard let url = Self.chooseFile(types: [.json], prompt: String(localized: "Use Theme")) else { return nil }
    guard let data = try? Data(contentsOf: url), data.count < 1_000_000, let file = DockThemeFile.decode(data) else {
      throw DockFileError.notATheme
    }
    return file.look
  }

  // MARK: Custom icons

  /// Lets the user pick an image for an app's tile, from the dock's menu.
  func chooseIcon(bundleID: String) {
    guard let path = pickIcon(bundleID: bundleID) else { return }
    var new = preferences
    new.customIcons[bundleID] = path
    apply(new)
  }

  /// Asks for an image and keeps a copy of it in Tsukumo's folder; nil if cancelled
  /// or the file is not an image.
  func pickIcon(bundleID: String) -> String? {
    guard let url = Self.chooseFile(types: [.image], prompt: String(localized: "Use Icon")) else { return nil }
    return try? DockCustomIcons.store(url, bundleID: bundleID).path
  }

  /// Asks for the Image mark's picture and keeps a copy of it beside the icons.
  func pickMarkPicture() -> String? {
    guard let url = Self.chooseFile(types: [.image], prompt: String(localized: "Use Picture")) else { return nil }
    return try? DockCustomIcons.store(url, bundleID: "mark").path
  }

  func resetIcon(bundleID: String) {
    var new = preferences
    new.customIcons[bundleID] = nil
    apply(new)
  }

  /// Deletes copies of icons and mark pictures nothing uses any more: not the dock in use, nor a profile.
  func forgetIcons(removedFrom old: DockSettings) {
    let removed = old.pictureFiles.subtracting(preferences.pictureFiles)
    guard !removed.isEmpty else { return }
    // The active profile's copy is the dock in use, perhaps not brought up to date yet.
    let kept = Set(profiles.list.filter { $0.id != profiles.active }.flatMap { $0.settings.pictureFiles })
    for path in removed where !kept.contains(path) {
      DockCustomIcons.remove(path: path)
    }
  }

  // MARK: Profiles

  func loadProfiles() {
    profiles = context.settings.value(forKey: Self.profilesKey, moduleID: context.moduleID) ?? DockProfiles()
  }

  func saveProfiles() {
    try? context.settings.set(profiles, forKey: Self.profilesKey, moduleID: context.moduleID)
  }

  /// A new profile, a copy of the dock in use, which it then becomes.
  func addProfile(named name: String) {
    profiles.add(name: name, items: items, settings: preferences)
    saveProfiles()
  }

  /// Keeps the dock in use in its profile and puts the other profile's dock in its place.
  func switchProfile(_ id: UUID) {
    guard id != profiles.active, let target = profiles.profile(id) else { return }
    profiles.store(items: items, settings: preferences)
    profiles.active = id
    saveProfiles()
    changeItems(target.items)
    apply(DockProfiles.settings(loading: target.settings, over: preferences))
  }

  /// Displays came or went: the display profile, or the dock it replaced.
  func displaysChanged() {
    let before = profiles
    let target = profiles.profile(forDisplays: Self.hasExternalDisplay)
    if let target {
      switchProfile(target)
    } else if profiles != before {
      saveProfiles()
    }
  }

  /// "With an external display" in Settings; nil for none. Applies at once.
  func setDisplayProfile(_ id: UUID?) {
    profiles.withDisplay = id
    profiles.beforeDisplay = nil
    saveProfiles()
    displaysChanged()
  }

  /// A display other than the Mac's own screen is connected.
  static var hasExternalDisplay: Bool {
    NSScreen.screens.contains { screen in
      guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
        return false
      }
      return CGDisplayIsBuiltin(number.uint32Value) == 0
    }
  }

  func removeProfile(_ id: UUID) {
    let removed = profiles.profile(id)?.settings ?? DockSettings()
    profiles.remove(id)
    saveProfiles()
    forgetIcons(removedFrom: removed)
  }

  func renameProfile(_ id: UUID, to name: String) {
    profiles.rename(id, to: name)
    saveProfiles()
  }

  /// Saves a profile as a file where the user chooses.
  func exportProfile(_ id: UUID) {
    profiles.store(items: items, settings: preferences)
    guard let profile = profiles.profile(id) else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = "\(profile.name).json"
    panel.prompt = String(localized: "Export")
    NSApp.activate()
    guard panel.runModal() == .OK, let url = panel.url else { return }
    try? DockProfileFile(profile: profile).encoded().write(to: url, options: .atomic)
  }

  /// Adds a profile from a file the user chooses, without switching to it. Throws if
  /// the file is not a profile.
  func importProfile() throws {
    guard let url = Self.chooseFile(types: [.json], prompt: String(localized: "Import")) else { return }
    guard let data = try? Data(contentsOf: url), data.count < 5_000_000, let file = DockProfileFile.decode(data) else {
      throw DockFileError.notAProfile
    }
    profiles.adding(imported: file, items: items, settings: preferences)
    saveProfiles()
  }

  /// "Profiles" at the end of every tile's menu, once there are two to switch between.
  func addProfilesMenu(to menu: NSMenu) {
    guard profiles.list.count > 1 else { return }
    let submenu = NSMenu()
    for profile in profiles.list {
      let item = DockMenuItem(profile.name) { [weak self] in self?.switchProfile(profile.id) }
      item.state = profile.id == profiles.active ? .on : .off
      submenu.addItem(item)
    }
    let parent = NSMenuItem(title: "Profiles", action: nil, keyEquivalent: "")
    parent.submenu = submenu
    menu.addItem(parent)
  }

  /// The app's name for Settings, or its bundle id if it is not installed.
  func appName(_ bundleID: String) -> String {
    bundleID == DockCustomIcons.trashKey ? String(localized: "Trash") : installedName(of: bundleID) ?? bundleID
  }

  /// "Change Icon…" for the Trash, and back to Apple's when one was chosen.
  func addTrashIconItems(to menu: NSMenu) {
    let key = DockCustomIcons.trashKey
    menu.addItem(DockMenuItem("Change Icon…") { [weak self] in self?.chooseIcon(bundleID: key) })
    if preferences.customIcons[key] != nil {
      menu.addItem(DockMenuItem("Use the Standard Icon") { [weak self] in self?.resetIcon(bundleID: key) })
    }
  }

  /// "Change Icon…" and, for an icon of the user's, the way back to the app's own.
  func addIconItems(bundleID: String, to menu: NSMenu) {
    menu.addItem(DockMenuItem("Change Icon…") { [weak self] in self?.chooseIcon(bundleID: bundleID) })
    if preferences.customIcons[bundleID] != nil {
      menu.addItem(DockMenuItem("Use the App's Own Icon") { [weak self] in self?.resetIcon(bundleID: bundleID) })
    }
  }

  private static func chooseFile(types: [UTType], prompt: String) -> URL? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.allowsMultipleSelection = false
    panel.allowedContentTypes = types
    panel.prompt = prompt
    NSApp.activate()
    guard panel.runModal() == .OK else { return nil }
    return panel.url
  }
}

/// A file that is not what the user meant to open.
enum DockFileError: LocalizedError {
  case notATheme, notAProfile

  var errorDescription: String? {
    switch self {
    case .notATheme: String(localized: "This file is not a Tsukumo dock theme.")
    case .notAProfile: String(localized: "This file is not a Tsukumo dock profile.")
    }
  }
}

/// Copies of the images chosen as apps' icons, in `Application Support/Tsukumo/Dock/Icons`,
/// so the dock keeps them if the original moves.
enum DockCustomIcons {
  static let largestFile = 20_000_000
  /// The Trash's picture is kept with the apps' under this name (DockFix's Trash icon).
  static let trashKey = "trash"

  static var folder: URL {
    let support =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
    return support.appendingPathComponent("Tsukumo/Dock/Icons", isDirectory: true)
  }

  /// Copies an image under a new name each time, so a new choice is never a cached picture.
  static func store(_ source: URL, bundleID: String, in folder: URL = folder) throws -> URL {
    let size = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    guard size > 0, size <= largestFile, NSImage(contentsOf: source) != nil else {
      throw CocoaError(.fileReadCorruptFile)
    }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let safe = bundleID.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "-" }.joined()
    let ext = source.pathExtension.isEmpty ? "png" : source.pathExtension.lowercased()
    let target = folder.appendingPathComponent("\(safe)-\(UUID().uuidString.prefix(8)).\(ext)")
    try FileManager.default.copyItem(at: source, to: target)
    return target
  }

  /// Deletes a copy, only inside the icons folder.
  static func remove(path: String, in folder: URL = folder) {
    let url = URL(fileURLWithPath: path).standardizedFileURL
    guard url.deletingLastPathComponent().path == folder.standardizedFileURL.path else { return }
    try? FileManager.default.removeItem(at: url)
  }
}
