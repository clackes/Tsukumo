// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import DockSystem
import ModuleKit
import Observation
import PrivateBridges
import SwiftUI

/// Tsukumo's own dock in place of Apple's (DESIGN.md §2.2.3, phase 1): pinned and
/// running apps, magnification, the launch bounce, running indicators and the Trash.
/// Apple's Dock is hidden through its own preferences and given back exactly as it
/// was when the module stops, also after a crash (journal and `DockGuard`).
@MainActor
public final class DockModule: TsukumoModule {
  public nonisolated static let descriptor = ModuleDescriptor(
    id: "dock",
    nameKey: "Dock",
    summaryKey: "Your own dock in place of Apple's.",
    guideKey: "Drag apps and folders in, around or out. Right-click anything for its options.",
    group: .dock,
    symbol: "dock.rectangle",
    tint: .indigo,
    energyClass: .low
  )

  /// What happened to Apple's Dock, for Settings.
  enum SystemDockStatus: Equatable {
    case shown
    case hidden
    /// Another dock replacement already hides it: Tsukumo leaves it alone.
    case hiddenByAnotherApp
    case failed(String)
  }

  let context: ModuleContext
  private(set) var preferences = DockSettings()
  private(set) var items: [DockItem] = []
  var systemDockStatus = SystemDockStatus.shown
  let running = RunningApps()
  /// Open disk images, while the settings show them beside the Trash.
  var diskImages: [DiskImage] = []
  private(set) var bar: DockBarController?
  let systemDock = SystemDock()
  var guardToken: ResourceBag.Token?
  var guardPID: pid_t = 0
  var guardRestarts = 0
  static let guardRestartLimit = 5
  /// Waits a moment after the last minimised window came back, then restarts Apple's
  /// Dock hidden live (`SystemDock.completeHide`).
  var hideCompletion: Task<Void, Never>?
  private var trashIsFull = false
  private var names: [String: String] = [:]
  /// The tiles laid out last: drags and drops refer to them by index.
  private(set) var tiles: [DockTile] = []
  let popover = DockPopover()
  /// Badges and minimised windows, read from Apple's hidden Dock (phase 4).
  let systemDockItems = SystemDockReader()
  /// The badges read last, to see one grow.
  var badgeWatch = BadgeWatch()
  /// The docks the user can switch between, their times, and window previews (phase 5).
  var profiles = DockProfiles()
  let scheduler = DockProfileScheduler()
  let previews = DockPreviews()
  let floatingPlayer = DockFloatingPlayer()
  var menuBarPlayer: DockMenuBarPlayerItem?
  private static let settingsKey = "settings"
  private static let itemsKey = "items"

  public init(context: ModuleContext) {
    self.context = context
  }

  public func start() async throws {
    let id = context.moduleID
    preferences = context.settings.value(forKey: Self.settingsKey, moduleID: id) ?? DockSettings()
    preferences.widgetLook = widgetLook.look
    if let saved: [DockItem] = context.settings.value(forKey: Self.itemsKey, moduleID: id) {
      items = joinFavorites(saved, isNew: false)
    } else {
      let pinned = DockItems.pinnedBundleIDs(from: SystemDockPreferences())
      items = joinFavorites(DockItems.defaults(pinned: pinned), isNew: true)
    }
    saveItems()
    loadProfiles()
    installBar()
    running.onChange = { [weak self] in self?.refresh() }
    running.tracksState = preferences.marks.isOn
    running.start(resources: context.resources)
    observeSystem()
    observeWidgets()
    observeShared()
    startSystemDockItems()
    startDiskImages()
    applySystemDock(takingOver: false)
    refreshTrash()
    refresh()
    followSchedule()
    startFloatingPlayer()
  }

  public func stop() async {
    previews.hide()
    popover.close()
    floatingPlayer.close()
    menuBarPlayer?.invalidate()
    menuBarPlayer = nil
    systemDockItems.stop()
    bar?.invalidate()
    bar = nil
    restoreSystemDock()
  }

  public var settings: AnyView {
    AnyView(DockSettingsView(module: self))
  }

  /// Turning the module off or uninstalling gives Apple's Dock back if a journal is
  /// left, for instance by a crash of both Tsukumo and its guard.
  public static func restoreSystemState() {
    let dock = SystemDock()
    if dock.isHidden { dock.restore() }
  }

  private func installBar() {
    let bar = DockBarController()
    bar.install(resources: context.resources)
    bar.view.onClick = { [weak self] tile, modifiers in self?.open(tile, modifiers: modifiers) }
    bar.view.menuProvider = { [weak self] tile in self?.menu(for: tile) }
    bar.view.widgetViewProvider = { [weak self] tile in
      guard case .widget(let id, let columns) = tile.kind,
        let view = self?.context.widgets.view(for: id, size: WidgetSize(columns: columns, rows: 1))
      else { return nil }
      return AnyView(view.environment(\.showWidgetDetail, self?.widgetDetailAction(tileID: tile.id)))
    }
    bar.view.onMove = { [weak self] from, destination in self?.moveTile(from: from, to: destination) }
    bar.view.onRemove = { [weak self] tile in self?.removeTile(tile) }
    bar.view.onDropIntoFolder = { [weak self] tile, folder in self?.moveApp(tile, intoFolder: folder) }
    bar.view.onDrop = { [weak self] urls, drop, copies in self?.handleDrop(urls, drop: drop, copies: copies) }
    bar.onHoverStart = { [weak self] in
      self?.refreshTrash()
      self?.systemDockItems.refreshSoon()
    }
    popover.ignoredWindow = bar.view.window
    bar.holdsOpen = { [weak self] in
      guard let self else { return false }
      return self.popover.isOpen || self.previews.isShowing
    }
    bar.onSideFrameChange = { [surfaces = context.surfaces] in surfaces.sideDockFrame = $0 }
    installPreviews(on: bar)
    self.bar = bar
  }

  private func observeSystem() {
    let resources = context.resources
    resources.addObserver(NSApplication.didChangeScreenParametersNotification) { [weak self] in
      self?.bar?.refresh()
      self?.displaysChanged()
    }
    // Finder empties and fills the Trash: read it again when the front app changes.
    // A full-screen app may have come to the front too.
    resources.addObserver(
      NSWorkspace.didActivateApplicationNotification, center: NSWorkspace.shared.notificationCenter
    ) { [weak self] in
      self?.refreshTrash()
      self?.bar?.checkFullScreen()
    }
    resources.addObserver(
      NSWorkspace.activeSpaceDidChangeNotification, center: NSWorkspace.shared.notificationCenter
    ) { [weak self] in self?.bar?.desktopChanged() }
  }

  /// Lays the bar out again from the items, the running apps and the widgets of the
  /// modules that are on.
  func refresh() {
    let catalog = context.widgets
    let edge = preferences.edge
    let widget: (String, Int) -> (name: String, columns: Int)? = { id, columns in
      guard let descriptor = catalog.descriptor(id), DockWidgets.canShow(descriptor),
        let shown = DockWidgets.columns(
          saved: columns, allowed: DockWidgets.columnsAllowed(descriptor.sizes), edge: edge)
      else { return nil }
      return (descriptor.nameKey, shown)
    }
    let tiles = DockItems.tiles(
      items: items, running: runningAppsForTiles, hidden: Set(preferences.hiddenApps),
      installedName: { [weak self] bundleID in self?.installedName(of: bundleID) }, widget: widget,
      folderName: { path in
        FileManager.default.fileExists(atPath: path) ? FileManager.default.displayName(atPath: path) : nil
      }, badges: shownBadges,
      minimized: preferences.showsMinimizedWindows ? systemDockItems.minimized : [], marks: preferences.marks,
      diskImages: diskImages)
    self.tiles = tiles
    bar?.update(tiles: tiles, settings: preferences, launching: running.launching, trashIsFull: trashIsFull)
  }

  /// Modules register and drop their widgets as they are turned on and off: the dock
  /// follows the catalog. Observation only, no polling.
  private func observeWidgets() {
    withObservationTracking {
      _ = context.widgets.descriptors
    } onChange: { [weak self] in
      guard let self else { return }
      Task { @MainActor in
        guard self.bar != nil else { return }
        self.refresh()
        self.observeWidgets()
      }
    }
  }

  func installedName(of bundleID: String) -> String? {
    if let name = names[bundleID] { return name }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
    let name = AppNames.name(ofAppAt: url)
    names[bundleID] = name
    return name
  }

  func refreshTrash() {
    let full = TrashState.isFull()
    guard full != trashIsFull else { return }
    trashIsFull = full
    refresh()
  }

  // MARK: Settings

  func apply(_ new: DockSettings) {
    let new = new.clamped
    guard new != preferences else { return }
    let old = preferences
    preferences = new
    try? context.settings.set(new, forKey: Self.settingsKey, moduleID: context.moduleID)
    widgetLook.look = new.widgetLook
    systemDockItems.pollsBadges = new.showsBadges
    systemDockItems.tracksMinimizedApps = new.marksMinimizedApps
    if new.showsDiskImages != old.showsDiskImages { refreshDiskImages() }
    if new.showsBadges != old.showsBadges || new.badgeOverrides != old.badgeOverrides { badgeWatch.reset() }
    running.tracksState = new.marks.isOn
    configurePreviews()
    updateFloatingPlayer()
    if new.hidesSystemDock != old.hidesSystemDock || new.systemDockOrientation != old.systemDockOrientation
      || new.hidesInFullScreen != old.hidesInFullScreen
    {
      applySystemDock(takingOver: false)
    }
    forgetIcons(removedFrom: old)
    refresh()
    NotificationCenter.default.post(name: Self.preferencesChanged, object: self)
  }

  /// "Hide it anyway": Apple's Dock is hidden by another app that is no longer running.
  func takeOverSystemDock() {
    applySystemDock(takingOver: true)
  }

  /// "Add Apps from Apple's Dock" (DockSystemDockApps.swift): `apps` after the kept ones.
  func addSystemDockApps(_ apps: [String]) {
    guard !apps.isEmpty else { return }
    items = DockItems.adding(apps, to: items)
    saveItems()
    refresh()
  }

  /// Back to Finder, the apps pinned in Apple's Dock, the running apps and the Trash.
  func resetItems() {
    items = DockItems.defaults(pinned: DockItems.pinnedBundleIDs(from: SystemDockPreferences()))
    saveItems()
    refresh()
  }

  /// "Use DockFix's Dock": DockFix's items and matching settings replace the dock in
  /// use, as "Use the apps of Apple's Dock again" does. Returns how many of DockFix's
  /// items had no match, or nil when its file cannot be read.
  @discardableResult
  func importDockFix() -> Int? {
    guard let data = try? Data(contentsOf: DockFixImport.fileURL),
      let result = DockFixImport.read(data, over: preferences)
    else { return nil }
    items = result.items
    saveItems()
    apply(result.settings)
    refresh()
    return result.skipped
  }

  func changeItems(_ new: [DockItem]) {
    guard new != items else { return }
    items = new
    saveItems()
    refresh()
    // Settings lists the widgets and websites in the dock.
    NotificationCenter.default.post(name: Self.preferencesChanged, object: self)
  }

  /// "Never Show in Dock": no tile for the app, even while it runs.
  func neverShow(_ bundleID: String) {
    let hidden = DockItems.hiding(bundleID, items: items, hidden: preferences.hiddenApps)
    if hidden.items != items {
      items = hidden.items
      saveItems()
    }
    var new = preferences
    new.hiddenApps = hidden.hidden
    apply(new)
  }

  /// Back in the dock while it runs (Settings → Dock → Hidden Apps).
  func showInDock(_ bundleID: String) {
    var new = preferences
    new.hiddenApps.removeAll { $0 == bundleID }
    apply(new)
  }

  func setPinned(_ pinned: Bool, bundleID: String) {
    items = pinned ? DockItems.pinning(bundleID, in: items) : DockItems.unpinning(bundleID, in: items)
    saveItems()
    refresh()
  }

  private func saveItems() {
    try? context.settings.set(items, forKey: Self.itemsKey, moduleID: context.moduleID)
    shareFavorites()
  }
}

// MARK: Launching

extension DockModule {
  /// Opens or brings forward an app, with all its windows unless the settings say
  /// otherwise. For a running app this also sends the reopen event, so an app with only
  /// minimised windows shows one.
  func launch(_ bundleID: String) {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
    if !running.apps.contains(where: { $0.bundleID == bundleID }) { running.willLaunch(bundleID) }
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    let options = preferences.activationOptions
    NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, _ in
      guard let pid = app?.processIdentifier else { return }
      Task { @MainActor in
        NSRunningApplication(processIdentifier: pid)?.activate(options: options)
      }
    }
  }
}
