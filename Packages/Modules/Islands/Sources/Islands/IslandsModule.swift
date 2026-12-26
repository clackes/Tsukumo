// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// Which edge islands are on and whether they stay visible. Saves from before 22 Dec 2026
/// may hold `dock`, the removed strip beside the Dock: it is ignored.
struct EdgePreferences: Codable, Equatable, Sendable {
  var right = true
  var left = false
  /// The strip beside the notch, out with the edge islands (DESIGN.md §2.1.9).
  var strip = true
  var pinned = false
  var waitsForTyping = true
  /// How high each island is on its edge: 0 at the top, 1 at the bottom.
  var rightPosition = 0.5
  var leftPosition = 0.5
  var stripSpot = StripSpot()

  init() {}

  /// Keys missing in older saves keep their default.
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    right = try container.decodeIfPresent(Bool.self, forKey: .right) ?? true
    left = try container.decodeIfPresent(Bool.self, forKey: .left) ?? false
    strip = try container.decodeIfPresent(Bool.self, forKey: .strip) ?? true
    pinned = try container.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
    waitsForTyping = try container.decodeIfPresent(Bool.self, forKey: .waitsForTyping) ?? true
    rightPosition = min(max((try? container.decodeIfPresent(Double.self, forKey: .rightPosition)) ?? 0.5, 0), 1)
    leftPosition = min(max((try? container.decodeIfPresent(Double.self, forKey: .leftPosition)) ?? 0.5, 0), 1)
    stripSpot = (try? container.decodeIfPresent(StripSpot.self, forKey: .stripSpot)) ?? StripSpot()
  }

  func position(_ side: EdgeSide) -> Double { side == .left ? leftPosition : rightPosition }

  mutating func setPosition(_ position: Double, _ side: EdgeSide) {
    if side == .left { leftPosition = position } else { rightPosition = position }
  }

  /// Right becomes left and left becomes right: which are on, and their heights.
  mutating func swapSides() {
    swap(&left, &right)
    swap(&leftPosition, &rightPosition)
  }

  func isOn(_ side: EdgeSide) -> Bool { side == .left ? left : right }
}

/// Edge islands with Tsukumo widgets (DESIGN.md §2.1.2). The notch island stays
/// in the `Island` module; both draw from the same `WidgetCatalog`.
@MainActor
public final class IslandsModule: TsukumoModule {
  public nonisolated static let descriptor = ModuleDescriptor(
    id: "islands",
    nameKey: "Edge Islands",
    summaryKey: "Widgets on the screen edges.",
    guideKey: "Rest the pointer on a side of the screen to open an island. Its widgets are the dock's too.",
    group: .islands,
    symbol: "rectangle.split.3x1.fill",
    tint: .purple,
    energyClass: .low
  )

  let context: ModuleContext
  var countdown: CountdownModel?
  var pomodoro: PomodoroModel?
  var controllers: [EdgeSide: EdgeIslandController] = [:]
  private(set) var strip: TopStripController?
  /// The timer's notice when neither the strip nor the Island can show it.
  var notice: ScreenNotice?
  /// The timer card under the notch whose Repeat would start the timer again.
  var timerCardID: UUID?
  /// The Folder widget's model, also used by Settings.
  private(set) var folder: FolderModel?
  /// The note, shared by the Notes widget and the panel tab: one text, one file.
  private(set) var notes: NotesModel?
  var todos: TodosModel?
  private(set) var launcher: LauncherModel?
  var worldClocks: WorldClocksModel?
  private(set) var activity: ActivityModel?
  var hotkeys: [EdgeSide: Hotkey] = [:]
  var hotkeyTokens: [EdgeSide: ResourceBag.Token] = [:]
  static let hotkeysKey = "hotkeys"
  var made: MadeWidgetsModel?
  let madePreview = MadePreviewWindow()
  var preferences = EdgePreferences()
  private static let preferencesKey = "edges"

  public init(context: ModuleContext) {
    self.context = context
  }

  public func start() async throws {
    registerWidgets()
    preferences = context.settings.value(forKey: Self.preferencesKey, moduleID: context.moduleID) ?? EdgePreferences()
    for side in EdgeSide.allCases where preferences.isOn(side) { install(side) }
    if preferences.strip { installStrip() }
    registerMadeWidgets()
    await listenForTimerCards()
    let stored: [String: Hotkey] = context.settings.value(forKey: Self.hotkeysKey, moduleID: context.moduleID) ?? [:]
    hotkeys = Dictionary(
      uniqueKeysWithValues: stored.compactMap { key, value in EdgeSide(rawValue: key).map { ($0, value) } })
    for side in EdgeSide.allCases { registerHotkey(for: side) }
    context.resources.addObserver(NSApplication.didChangeScreenParametersNotification) { [weak self] in
      self?.controllers.values.forEach { $0.layout() }
      self?.strip?.layout()
    }
  }

  /// Clock, Timer, Notes, Downloads and Mirror: widgets of their own, not of another module.
  private func registerWidgets() {
    let countdown = CountdownModel()
    self.countdown = countdown
    countdown.onFinish = { [weak self, weak countdown] in
      guard let countdown else { return }
      self?.timerFinished(countdown)
    }
    context.resources.add(.task) { countdown.reset() }
    // One calendar reading for the date widgets and the month the clocks open.
    let calendar = WeekCalendarModel()
    context.resources.add(.observer) { calendar.stop() }
    let id = context.moduleID
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.clock", nameKey: "Clock", symbol: "clock", sizes: [.wide, .small, .large], moduleID: id),
      in: context.resources
    ) { ClockWidget(size: $0).modifier(OpensCalendar(model: calendar)) }
    context.widgets.register(
      WidgetDescriptor(id: "islands.timer", nameKey: "Timer", symbol: "timer", sizes: [.wide, .large], moduleID: id),
      in: context.resources
    ) { TimerWidget(size: $0, model: countdown) }
    registerPomodoroWidget()

    let notes = NotesModel()
    self.notes = notes
    context.resources.add(.other) { notes.flush() }
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.notes", nameKey: "Notes", symbol: "note.text", sizes: [.large, .wide], moduleID: id),
      in: context.resources
    ) { _ in NotesWidget(model: notes) }
    registerTodosWidget()
    registerTrayWidget()
    registerPrompterWidget()

    let downloads = DownloadsModel()
    context.resources.add(.subscription) { downloads.reset() }
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.downloads", nameKey: "Downloads", symbol: "arrow.down.circle", sizes: [.wide, .large],
        moduleID: id),
      in: context.resources
    ) { DownloadsWidget(size: $0, model: downloads) }

    registerMirrorWidget()
    registerFolderWidget()
    registerLauncherWidget()
    registerClockWidgets(calendar: calendar)
    registerActivityWidget()
    registerCalendarWidgets(calendar)
    registerNowPlayingWidget()
    FavoriteAppsWidget.register(in: context)
    registerConnectedWidgets()
  }

  /// With the strip: "Done" beside the notch (Island module) and, also without it, a card
  /// with Repeat and Stop in the strip. Without the strip: that card under the notch.
  private func timerFinished(_ countdown: CountdownModel) {
    guard let strip else {
      showTimerCard()
      return
    }
    let alert = NotchAlert(
      symbol: "timer", short: String(localized: "Done"), title: String(localized: "Timer finished"),
      tint: .orange)
    let events = context.events
    Task { await events.publish(alert, on: .notchAlerts) }
    strip.showTimerFinished(duration: countdown.lastDuration) {
      countdown.start(countdown.lastDuration)
    }
  }

  /// Swivora's contribution grid with local data (DESIGN.md §2.1.8).
  private func registerActivityWidget() {
    let activity = ActivityModel()
    self.activity = activity
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.activity", nameKey: "Activity", symbol: "square.grid.3x3.square", sizes: [.wide, .large],
        moduleID: context.moduleID),
      in: context.resources
    ) { ActivityWidget(size: $0, model: activity) }
  }

  /// The launcher (DESIGN.md §2.1.7): a page of its own, first on the left island.
  private func registerLauncherWidget() {
    let id = context.moduleID
    let settings = context.settings
    let launcher = LauncherModel(
      saved: settings.value(forKey: "launcher", moduleID: id) ?? LauncherSaved(),
      favorites: settings.shared(FavoriteApps.self))
    try? settings.set(launcher.saved, forKey: "launcher", moduleID: id)
    launcher.onSave = { saved in try? settings.set(saved, forKey: "launcher", moduleID: id) }
    self.launcher = launcher
    context.widgets.register(
      WidgetDescriptor(
        id: IslandsLayout.launcherID, nameKey: "Launcher", symbol: "square.grid.3x3.fill",
        sizes: IslandsLayout.launcherSizes, moduleID: id),
      in: context.resources
    ) { LauncherWidget(size: $0, model: launcher) }
  }

  private func registerFolderWidget() {
    let id = context.moduleID
    let settings = context.settings
    let folder = FolderModel(bookmark: settings.value(forKey: "folder", moduleID: id))
    folder.onChoose = { bookmark in try? settings.set(bookmark, forKey: "folder", moduleID: id) }
    self.folder = folder
    context.resources.add(.other) { folder.reset() }
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.folder", nameKey: "Folder", symbol: "folder", sizes: [.wide, .large], moduleID: id),
      in: context.resources
    ) { FolderWidget(size: $0, model: folder) }
  }

  public func stop() async {
    controllers.values.forEach { $0.invalidate() }
    controllers.removeAll()
    // Gone with the module: the next start builds a new one.
    strip?.invalidate()
    strip = nil
    notice?.close()
    notice = nil
    hotkeyTokens.removeAll()
    countdown = nil
    pomodoro = nil
    folder = nil
    notes = nil
    todos = nil
    launcher = nil
    worldClocks = nil
    activity = nil
  }

  public var settings: AnyView {
    AnyView(IslandsSettingsView(module: self))
  }

  /// The tab in Tsukumo's panel: the islands' switches and the note (the scratchpad).
  public var panel: AnyView? {
    guard let notes else { return nil }
    return AnyView(IslandsPanelView(module: self, notes: notes))
  }

  // MARK: Edges

  func setEdge(_ side: EdgeSide, on: Bool) {
    if side == .left { preferences.left = on } else { preferences.right = on }
    savePreferences()
    if on { install(side) } else { controllers.removeValue(forKey: side)?.invalidate() }
    registerHotkey(for: side)
    updateStrip()
  }

  func setWaitsForTyping(_ waits: Bool) {
    preferences.waitsForTyping = waits
    savePreferences()
    controllers.values.forEach { $0.waitsForTyping = waits }
  }

  func setPinned(_ pinned: Bool) {
    preferences.pinned = pinned
    savePreferences()
    controllers.values.forEach { $0.isPinned = pinned }
    strip?.isPinned = pinned
  }

  /// Opens the island in edit mode; it stays out until Done.
  func editLayout(_ side: EdgeSide) {
    if controllers[side] == nil { setEdge(side, on: true) }
    guard let controller = controllers[side] else { return }
    controller.show()
    controller.model.board.isEditing = true
  }

  /// Swivora's Overview as a new page of the right island, shown at once.
  func addOverviewPage() {
    if controllers[.right] == nil { setEdge(.right, on: true) }
    guard let controller = controllers[.right] else { return }
    let board = controller.model.board
    // Pressed again: the page already there is shown, not a copy.
    if let existing = IslandsLayout.overviewPageIndex(in: board.grid) {
      board.page = existing
    } else {
      board.appendPage(IslandsLayout.overviewPage())
    }
    controller.show()
  }

  /// Back to the default layout, or to `grid` (an imported one).
  func resetLayout(_ side: EdgeSide, to grid: WidgetGrid? = nil) {
    try? context.settings.set(grid, forKey: IslandsLayout.key(side), moduleID: context.moduleID)
    guard controllers[side] != nil else { return }
    controllers.removeValue(forKey: side)?.invalidate()
    install(side)
  }

  static let launcherOfferedKey = "launcherOffered"

  private func install(_ side: EdgeSide) {
    guard controllers[side] == nil else { return }
    let key = IslandsLayout.key(side)
    let saved: WidgetGrid? = context.settings.value(forKey: key, moduleID: context.moduleID)
    var grid = IslandsLayout.validated(saved, side: side)
    let moduleID = context.moduleID
    let settings = context.settings
    // A left island saved before the launcher gets it once, as a new first page; the
    // user's pages follow, and removing it later is final.
    let offeredKey = Self.launcherOfferedKey
    if side == .left, settings.value(forKey: offeredKey, moduleID: moduleID, as: Bool.self) != true {
      grid = IslandsLayout.addingLauncher(to: grid)
      try? settings.set(grid, forKey: key, moduleID: moduleID)
      try? settings.set(true, forKey: offeredKey, moduleID: moduleID)
    }
    let model = EdgeIslandModel(side: side, grid: grid)
    let catalog = context.widgets
    model.board.isAvailable = { [weak catalog] id in catalog?.descriptor(id) != nil }
    // Swivora's title on the Overview page, wherever the user moved it.
    model.board.pageTitle = { [weak board = model.board] index in
      guard let board, IslandsLayout.overviewPageIndex(in: board.grid) == index else { return nil }
      return String(localized: "Overview")
    }
    // The key of the edge it is on now: it may be dragged to the other one.
    model.board.onChange = { [weak model] grid in
      guard let model else { return }
      try? settings.set(grid, forKey: IslandsLayout.key(model.side), moduleID: moduleID)
    }
    model.board.openSettings = { [events = context.events] in events.requestSettings(of: moduleID) }
    let controller = EdgeIslandController(
      model: model, catalog: context.widgets, looks: IslandLooks(settings: settings))
    controller.position = preferences.position(side)
    controller.onDrop = { [weak self, weak controller] target, position in
      guard let self, let controller else { return }
      self.move(controller.model.side, to: target, position: position)
    }
    controller.onShownChange = { [weak self] in self?.updateStrip() }
    controller.install(resources: context.resources)
    controller.isPinned = preferences.pinned
    controller.waitsForTyping = preferences.waitsForTyping
    controller.sideDockFrame = context.surfaces.sideDockFrame
    controllers[side] = controller
    observeDock(controller)
    context.resources.add(.window) { [weak controller] in controller?.invalidate() }
    observeBusy(model, controller: controller)
  }

  /// Tsukumo's dock on the island's edge: the island comes out beside it.
  private func observeDock(_ controller: EdgeIslandController) {
    let surfaces = context.surfaces
    withObservationTracking {
      _ = surfaces.sideDockFrame
    } onChange: { [weak self, weak controller] in
      Task { @MainActor in
        guard let self, let controller, self.controllers[controller.model.side] === controller else { return }
        controller.sideDockFrame = surfaces.sideDockFrame
        self.observeDock(controller)
      }
    }
  }

  /// Edit mode and library keep the island open; when they end it may hide again.
  private func observeBusy(_ model: EdgeIslandModel, controller: EdgeIslandController) {
    withObservationTracking {
      _ = model.isBusy
    } onChange: { [weak self, weak model, weak controller] in
      Task { @MainActor in
        guard let model, let controller, self?.controllers[model.side] === controller else { return }
        controller.busyChanged()
        self?.observeBusy(model, controller: controller)
      }
    }
  }

  func savePreferences() {
    try? context.settings.set(preferences, forKey: Self.preferencesKey, moduleID: context.moduleID)
  }
}

// MARK: Shortcuts

extension IslandsModule {
  /// Saves the island's shortcut and registers it while the island is on. Returns
  /// the problem to show in Settings, if any.
  @discardableResult
  func setHotkey(_ hotkey: Hotkey?, for side: EdgeSide) -> String? {
    hotkeys[side] = hotkey
    let stored = Dictionary(uniqueKeysWithValues: hotkeys.map { ($0.key.rawValue, $0.value) })
    try? context.settings.set(stored, forKey: Self.hotkeysKey, moduleID: context.moduleID)
    return registerHotkey(for: side)
  }

  @discardableResult
  func registerHotkey(for side: EdgeSide) -> String? {
    unregisterHotkey(for: side)
    guard let hotkey = hotkeys[side], preferences.isOn(side) else { return nil }
    do {
      let subscription = try context.hotkeys.register(hotkey) { [weak self] in
        self?.controllers[side]?.toggleFromKeyboard()
      }
      hotkeyTokens[side] = context.resources.addHotkey(subscription)
      return nil
    } catch HotkeyError.unsupportedCombination {
      return String(localized: "The shortcut needs ⌘ or ⌃.")
    } catch {
      return String(localized: "Shortcut already in use.")
    }
  }

  func unregisterHotkey(for side: EdgeSide) {
    if let token = hotkeyTokens.removeValue(forKey: side) { context.resources.cancel(token) }
  }
}

// MARK: Strip beside the notch

extension IslandsModule {
  func setStrip(on: Bool) {
    preferences.strip = on
    savePreferences()
    if on {
      installStrip()
    } else {
      strip?.invalidate()
      strip = nil
    }
  }

  /// Out in edit mode; it stays until Done.
  func editStrip() {
    if strip == nil { setStrip(on: true) }
    strip?.model.board.isEditing = true
  }

  func resetStrip(to grid: WidgetGrid? = nil) {
    try? context.settings.set(grid, forKey: TopStripLayout.key, moduleID: context.moduleID)
    guard strip != nil else { return }
    strip?.invalidate()
    strip = nil
    installStrip()
  }

  private func installStrip() {
    guard strip == nil else { return }
    let key = TopStripLayout.key
    let moduleID = context.moduleID
    let settings = context.settings
    let saved: WidgetGrid? = settings.value(forKey: key, moduleID: moduleID)
    let model = TopStripModel(grid: TopStripLayout.validated(saved))
    model.board.onChange = { grid in try? settings.set(grid, forKey: key, moduleID: moduleID) }
    let strip = TopStripController(model: model, catalog: context.widgets, looks: IslandLooks(settings: settings))
    strip.spot = preferences.stripSpot
    strip.onDrop = { [weak self] in self?.stripMoved(to: $0) }
    strip.install(resources: context.resources)
    strip.isPinned = preferences.pinned
    self.strip = strip
    context.resources.add(.window) { [weak strip] in strip?.invalidate() }
    updateStrip()
  }

  /// The strip comes out with any edge island.
  private func updateStrip() {
    strip?.followsIsland = controllers.values.contains { $0.isShown }
  }
}
