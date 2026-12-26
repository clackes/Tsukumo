// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import Observation

/// The launcher's tabs, as Swivora's: what was used lately, what the user pinned, and
/// sets of apps opened together.
enum LauncherTab: String, CaseIterable, Sendable {
  case recents, pinned, workspaces
}

/// A named set of apps the launcher opens together.
struct LauncherWorkspace: Codable, Hashable, Identifiable, Sendable {
  var id = UUID()
  var name: String
  /// Paths of the apps' bundles.
  var apps: [String]
}

/// What the launcher keeps between runs: pinned items and workspaces.
struct LauncherSaved: Codable, Equatable, Sendable {
  /// Paths of pinned apps, folders and files, in the user's order.
  var pinned: [String] = []
  var workspaces: [LauncherWorkspace] = []

  init() {}

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    pinned = (try? container.decodeIfPresent([String].self, forKey: .pinned)) ?? []
    workspaces = (try? container.decodeIfPresent([LauncherWorkspace].self, forKey: .workspaces)) ?? []
  }

  mutating func togglePin(_ path: String) {
    if let index = pinned.firstIndex(of: path) {
      pinned.remove(at: index)
    } else {
      pinned.append(path)
    }
  }

  /// A workspace of the given apps, named "Workspace N" with the first free N.
  @discardableResult
  mutating func addWorkspace(apps: [String]) -> LauncherWorkspace? {
    guard !apps.isEmpty else { return nil }
    let names = Set(workspaces.map(\.name))
    var number = workspaces.count + 1
    while names.contains("Workspace \(number)") { number += 1 }
    let workspace = LauncherWorkspace(name: "Workspace \(number)", apps: apps)
    workspaces.append(workspace)
    return workspace
  }

  mutating func renameWorkspace(_ id: UUID, to name: String) {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let index = workspaces.firstIndex(where: { $0.id == id }) else { return }
    workspaces[index].name = String(trimmed.prefix(40))
  }

  mutating func removeWorkspace(_ id: UUID) {
    workspaces.removeAll { $0.id == id }
  }
}

/// The launcher's state (DESIGN.md §2.1.7). Spotlight is asked when the launcher
/// appears and when a search starts, off the main thread; nothing runs while it is not
/// on screen.
@MainActor
@Observable
final class LauncherModel {
  var tab = LauncherTab.recents
  var query = "" {
    didSet { if query != oldValue { searchChanged() } }
  }
  private(set) var recents: [LauncherApp] = []
  private(set) var results: (apps: [LauncherApp], documents: [LauncherDocument]) = ([], [])
  private(set) var saved: LauncherSaved
  /// Apps whose documents are shown under them.
  var expanded: Set<String> = []
  /// The workspace whose name is being edited.
  var renaming: UUID?
  @ObservationIgnored var onSave: ((LauncherSaved) -> Void)?
  /// The apps pinned here: the app's one list of them (`FavoriteApps`).
  @ObservationIgnored let favorites: FavoriteApps
  @ObservationIgnored private var bundleIDs: [String: String?] = [:]
  @ObservationIgnored private var installed: [LauncherApp]?
  @ObservationIgnored private var loading: Task<Void, Never>?
  @ObservationIgnored private var loadingInstalled = false
  @ObservationIgnored private var viewers = 0
  @ObservationIgnored private var icons: [String: NSImage] = [:]

  /// Apps pinned here before the list was shared join it; files and folders stay.
  init(saved: LauncherSaved = LauncherSaved(), favorites: FavoriteApps) {
    self.favorites = favorites
    self.saved = saved
    self.saved.pinned = saved.pinned.filter { FavoriteApps.bundleID(ofAppAt: $0) == nil }
    favorites.add(saved.pinned.compactMap(FavoriteApps.bundleID(ofAppAt:)))
  }

  /// The Pinned tab: the shared apps, then the files and folders pinned here.
  var pinned: [String] {
    favorites.apps.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path } + saved.pinned
  }

  private func bundleID(_ path: String) -> String? {
    if let known = bundleIDs[path] { return known }
    let found = FavoriteApps.bundleID(ofAppAt: path)
    bundleIDs[path] = found
    return found
  }

  // MARK: Lifetime

  func viewerAppeared() {
    viewers += 1
    guard viewers == 1 else { return }
    reload()
  }

  func viewerDisappeared() {
    viewers = max(0, viewers - 1)
    guard viewers == 0 else { return }
    loading?.cancel()
    loading = nil
    installed = nil
    icons = [:]
    bundleIDs = [:]
    query = ""
    expanded = []
    renaming = nil
  }

  /// A file's or app's icon, kept while the launcher is on screen.
  func icon(_ path: String) -> NSImage {
    if let icon = icons[path] { return icon }
    let icon = NSWorkspace.shared.icon(forFile: path)
    icons[path] = icon
    return icon
  }

  /// An app's name in the user's language; a file's or folder's as the Finder shows it.
  func name(_ path: String) -> String {
    if path.hasSuffix(".app") { return AppNames.name(ofAppAt: URL(fileURLWithPath: path)) }
    return FileManager.default.displayName(atPath: path)
  }

  /// Reads the recent apps and documents again.
  func reload() {
    loading?.cancel()
    // Tsukumo itself is not listed: it is already open (seen first in Recents, 22 Dec 2026).
    let own = Bundle.main.bundleIdentifier
    loading = Task { [weak self] in
      let recents = await Task.detached(priority: .userInitiated) { () -> [LauncherApp] in
        let isOwn = { (path: String) in own != nil && Bundle(path: path)?.bundleIdentifier == own }
        let apps = LauncherSpotlight.recentApps().filter { !isOwn($0.path) }
        let documents = LauncherSpotlight.recentDocuments().filter { !isOwn($0.appPath ?? "") }
        return LauncherIndex.recents(apps: apps, documents: documents) {
          AppNames.name(ofAppAt: URL(fileURLWithPath: $0))
        }
      }.value
      guard !Task.isCancelled, let self else { return }
      self.recents = recents
      self.searchChanged()
    }
  }

  // MARK: Search

  private func searchChanged() {
    guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
      results = ([], [])
      return
    }
    guard let installed else {
      loadInstalled()
      return
    }
    let documents = recents.flatMap(\.documents)
    var apps = installed
    for app in recents where !apps.contains(where: { $0.path == app.path }) { apps.append(app) }
    results = LauncherIndex.search(query, apps: apps, documents: documents)
  }

  private func loadInstalled() {
    guard !loadingInstalled else { return }
    loadingInstalled = true
    Task { [weak self] in
      let apps = await Task.detached(priority: .userInitiated) { () -> [LauncherApp] in
        LauncherSpotlight.installedApps()
          .filter { LauncherIndex.isListedApp($0.path) }
          .map {
            LauncherApp(
              path: $0.path, name: AppNames.name(ofAppAt: URL(fileURLWithPath: $0.path)), lastUsed: $0.lastUsed)
          }
      }.value
      guard let self else { return }
      self.loadingInstalled = false
      guard self.viewers > 0 else { return }
      self.installed = apps
      self.searchChanged()
    }
  }

  /// Return in the search field: the first result.
  func openFirstResult() {
    if let app = results.apps.first {
      open(app.path)
    } else if let document = results.documents.first {
      open(document.path)
    }
  }

  // MARK: Actions

  func open(_ path: String) {
    NSWorkspace.shared.open(URL(fileURLWithPath: path))
  }

  /// A document opened with the app it was listed under.
  func open(_ document: LauncherDocument, with app: LauncherApp) {
    let configuration = NSWorkspace.OpenConfiguration()
    NSWorkspace.shared.open(
      [URL(fileURLWithPath: document.path)], withApplicationAt: URL(fileURLWithPath: app.path),
      configuration: configuration)
  }

  func showInFinder(_ path: String) {
    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
  }

  func isPinned(_ path: String) -> Bool {
    if let app = bundleID(path) { return favorites.contains(app) }
    return saved.pinned.contains(path)
  }

  func togglePin(_ path: String) {
    if let app = bundleID(path) {
      if favorites.contains(app) { favorites.remove(app) } else { favorites.add([app]) }
      return
    }
    saved.togglePin(path)
    onSave?(saved)
  }

  /// Pins files dropped on the launcher.
  func pin(_ urls: [URL]) {
    for url in urls where !isPinned(url.path) { togglePin(url.path) }
  }

  /// A workspace of the apps open now, other than Finder and Tsukumo.
  func saveOpenApps() {
    let own = Bundle.main.bundleIdentifier
    let apps = NSWorkspace.shared.runningApplications
      .filter {
        $0.activationPolicy == .regular && $0.bundleIdentifier != own && $0.bundleIdentifier != "com.apple.finder"
      }
      .compactMap { $0.bundleURL?.path }
    guard saved.addWorkspace(apps: apps) != nil else { return }
    onSave?(saved)
  }

  /// Opens every app of the workspace; the last one comes to the front.
  func open(_ workspace: LauncherWorkspace) {
    for (index, path) in workspace.apps.enumerated() {
      let configuration = NSWorkspace.OpenConfiguration()
      configuration.activates = index == workspace.apps.count - 1
      NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: configuration)
    }
  }

  func renameWorkspace(_ id: UUID, to name: String) {
    renaming = nil
    saved.renameWorkspace(id, to: name)
    onSave?(saved)
  }

  func removeWorkspace(_ id: UUID) {
    if renaming == id { renaming = nil }
    saved.removeWorkspace(id)
    onSave?(saved)
  }

  // MARK: Menus

  /// Right-click on an app, a file or a folder.
  func menu(for path: String) -> [NSMenuItem] {
    [
      ActionMenuItem(isPinned(path) ? String(localized: "Unpin") : String(localized: "Pin")) { [weak self] in
        self?.togglePin(path)
      },
      ActionMenuItem(String(localized: "Show in Finder")) { [weak self] in self?.showInFinder(path) },
    ]
  }

  /// Right-click on a workspace.
  func menu(for workspace: LauncherWorkspace) -> [NSMenuItem] {
    let id = workspace.id
    return [
      ActionMenuItem(String(localized: "Open All")) { [weak self] in self?.open(workspace) },
      ActionMenuItem(String(localized: "Rename")) { [weak self] in self?.renaming = id },
      .separator(),
      ActionMenuItem(String(localized: "Delete")) { [weak self] in self?.removeWorkspace(id) },
    ]
  }
}
