// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit

/// A panel that never takes the keyboard: clicks on the dock leave the front app alone.
final class DockPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  // The bar sees every event first: a press that turns into a drag on a widget is the
  // bar's from then on (`DockBarView.routeWindowEvent`).
  override func sendEvent(_ event: NSEvent) {
    if let bar = contentView as? DockBarView, bar.routeWindowEvent(event) { return }
    super.sendEvent(event)
  }

  /// Ends the press for the views under it, with a release far outside every control,
  /// so no button fires and no gesture carries on.
  func cancelPress(like event: NSEvent) {
    guard
      let release = NSEvent.mouseEvent(
        with: .leftMouseUp, location: CGPoint(x: -10_000, y: -10_000), modifierFlags: [],
        timestamp: event.timestamp, windowNumber: windowNumber, context: nil, eventNumber: event.eventNumber,
        clickCount: 1, pressure: 0)
    else { return }
    super.sendEvent(release)
  }
}

/// The dock's window on the main screen (DESIGN.md §2.2.3). At rest the window is as
/// big as the bar, so it covers nothing else; while the pointer is inside, or a tile
/// bounces, it grows away from the edge and along it to make room for the magnified
/// tiles and the title, and shrinks back once the magnification has eased out.
@MainActor
final class DockBarController {
  let view = DockBarView(frame: .zero)
  private var panel: DockPanel?
  private var isExpanded = false
  private var settings = DockSettings()
  private var tiles: [DockTile] = []
  private var launching: Set<String> = []
  private var trashIsFull = false
  private(set) var icons = IconCache()
  /// Activity Monitor's live icon (DockActivityIcon.swift).
  let activitySampler = ActivityIconSampler()
  var activityKind = DockActivityIcon.appIcon
  /// Waits for the next picture of Calendar's or Clock's icon (`LiveIcons`).
  private var liveIconTask: Task<Void, Never>?
  private var liveBundleIDs: Set<String> = []
  /// The pointer has just entered the bar.
  var onHoverStart: (() -> Void)?
  /// Auto-hide: the band at the edge that brings the bar back.
  private var trigger: DockEdgeTrigger?
  /// Auto-hide: the bar is out of sight past the edge.
  private(set) var isTucked = false
  private var isSliding = false
  private var revealTask: Task<Void, Never>?
  private var hideTask: Task<Void, Never>?
  /// Where the bar is while it is out on a side edge, `nil` otherwise: the edge islands
  /// make room for it.
  var onSideFrameChange: ((CGRect?) -> Void)?
  private var sideFrame: CGRect?
  /// Something opened from the dock outside the bar (a folder's grid, a widget's
  /// popover, window previews): the bar stays out while it shows.
  var holdsOpen: () -> Bool = { false }
  /// The screen the bar is on, and the bands that move it to another (DockDisplays.swift).
  private var screenID: CGDirectDisplayID?
  private let switcher = DockScreenSwitcher()

  init() {
    view.iconProvider = { [weak self] tile, pixels in self?.icon(for: tile, pixels: pixels) }
    view.onHover = { [weak self] hovering in
      guard let self else { return }
      guard hovering else {
        self.scheduleHide()
        return
      }
      self.hideTask?.cancel()
      self.setExpanded(true)
      self.onHoverStart?()
    }
    view.onSettle = { [weak self] in
      guard let self, self.launching.isEmpty else { return }
      self.setExpanded(false)
    }
    view.menuWatcher.onClose = { [weak self] in self?.scheduleHide() }
  }

  func install(resources: ResourceBag) {
    let panel = DockPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.level = SurfaceLevel.dock.windowLevel
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.isMovable = false
    panel.acceptsMouseMovedEvents = true
    panel.collectionBehavior = DockAutoHide.behavior(overFullScreen: false)
    panel.contentView = view
    self.panel = panel
    // Following the pointer, the dock starts on the screen the pointer is on.
    screenID = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }.flatMap(DockDisplays.displayID(of:))
    switcher.onSwitch = { [weak self] id in self?.move(toScreen: id) }
    resources.add(.window) { [weak self] in self?.invalidate() }
  }

  func invalidate() {
    liveIconTask?.cancel()
    liveIconTask = nil
    activitySampler.stop()
    revealTask?.cancel()
    hideTask?.cancel()
    fullScreenTask?.cancel()
    trigger?.remove()
    trigger = nil
    switcher.removeAll()
    view.stopFocusLink()
    panel?.orderOut(nil)
    panel?.close()
    panel = nil
    updateSideFrame()
  }

  /// New tiles, settings or launch state: lays the bar out again.
  func update(tiles: [DockTile], settings: DockSettings, launching: Set<String>, trashIsFull: Bool) {
    let autoHid = autoHides
    let presence = self.settings.fullScreen
    let rules = self.settings.fullScreenRules
    self.tiles = tiles
    self.settings = settings
    if settings.fullScreen != presence || settings.fullScreenRules != rules {
      fullScreenPresence = currentFullScreenPresence()
    }
    self.launching = launching
    self.trashIsFull = trashIsFull
    let changedIcons = icons.configure(
      shape: settings.look.iconShape, customIcons: settings.customIcons, plateCorner: settings.plateCorner)
    if autoHides != autoHid { autoHideChanged(animated: true) }
    refresh()
    if !changedIcons.isEmpty { view.reloadImages(ofBundleIDs: changedIcons) }
    updateActivityIcon(kind: settings.activityIcon, tiles: tiles)
    let live = Set(tiles.compactMap(\.bundleID).filter(LiveIcons.isLive))
    if live != liveBundleIDs {
      liveBundleIDs = live
      scheduleLiveIcons()
    }
  }

  /// Draws Calendar's and Clock's icons again now (after a wake or a clock change) and
  /// waits for their next change: one timer, only while one of them is in the dock.
  /// One jump for these apps' tiles (a badge grew); the window grows for it.
  func bounceOnce(_ bundleIDs: Set<String>) {
    guard view.bounceOnce(bundleIDs) else { return }
    refresh()
  }

  func refreshLiveIcons() {
    view.reloadImages(ofBundleIDs: liveBundleIDs)
    scheduleLiveIcons()
  }

  private func scheduleLiveIcons() {
    liveIconTask?.cancel()
    guard let next = LiveIcons.nextChange(after: Date(), bundleIDs: liveBundleIDs) else {
      liveIconTask = nil
      return
    }
    liveIconTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(max(0.5, next.timeIntervalSinceNow + 0.05)), tolerance: .milliseconds(500))
      guard !Task.isCancelled else { return }
      self?.refreshLiveIcons()
    }
  }

  /// Lays the window out again (the screen changed, or the content did).
  func refresh() {
    defer { updateSideFrame() }
    chooseScreen()
    guard let panel, let screen else { return }
    let geometry = DockGeometry(settings: settings, tiles: tiles, screen: screen.frame)
    view.content = DockBarView.Content(
      settings: settings, tiles: geometry.tiles, metrics: geometry.metrics, launching: launching,
      trashIsFull: trashIsFull, barLength: geometry.barLength, scrollRange: geometry.scrollRange)
    // A bouncing tile needs the room above the bar; with nothing moving the window
    // shrinks back to the bar, so it covers nothing.
    if !view.bounceDelegates.isEmpty {
      isExpanded = true
    } else if !view.isHovering, view.link == nil {
      isExpanded = false
    }
    let frame = isExpanded ? geometry.expandedFrame : geometry.restFrame
    // An app whose rule is "Never": no bar and no edge band over its full screen.
    guard fullScreenPresence != .never else {
      panel.orderOut(nil)
      trigger?.remove()
      trigger = nil
      switcher.removeAll()
      return
    }
    placeTrigger(rest: geometry.restFrame, screen: screen.frame)
    // Sliding, the animation owns the frame; tucked away, the window stays out.
    let behavior = DockAutoHide.behavior(overFullScreen: settings.joinsFullScreen)
    if panel.collectionBehavior != behavior { panel.collectionBehavior = behavior }
    trigger?.setOverFullScreen(settings.joinsFullScreen)
    guard !isSliding, !(autoHides && isTucked) else { return }
    if panel.frame != frame { panel.setFrame(frame, display: true) }
    if !panel.isVisible { panel.orderFrontRegardless() }
  }

  // MARK: Auto-hide

  /// The bar hides by itself: the user's choice, or a full-screen app in front with
  /// the dock "at the edge" there.
  private var autoHides: Bool {
    settings.autoHides || fullScreenPresence == .atEdge
  }

  /// How the bar stands over the full-screen app in front on its screen (its rule, or
  /// the general choice); nil with none, or when no choice depends on it.
  private var fullScreenPresence: DockFullScreen?

  private var fullScreenTask: Task<Void, Never>?

  private func autoHideChanged(animated: Bool) {
    revealTask?.cancel()
    hideTask?.cancel()
    if autoHides {
      // Turned on from Settings, with the pointer away: the bar slides away at once.
      if animated || isPointerOnDock { scheduleHide() } else { tuckNow() }
    } else {
      isTucked = false
    }
  }

  /// Out of sight at once: a full-screen app came to the front.
  private func tuckNow() {
    guard let panel, let screen else { return }
    isTucked = true
    panel.orderOut(nil)
    panel.setFrame(DockAutoHide.tuckedFrame(panel.frame, edge: settings.edge, screen: screen.frame), display: false)
    isExpanded = false
  }

  private func placeTrigger(rest: CGRect, screen: CGRect) {
    guard autoHides else {
      trigger?.remove()
      trigger = nil
      return
    }
    let trigger = trigger ?? makeTrigger()
    trigger.place(
      DockAutoHide.triggerFrame(
        edge: settings.edge, screen: screen, bar: rest, distance: settings.distance, revealed: !isTucked,
        sensitivity: settings.revealSensitivity))
  }

  private func makeTrigger() -> DockEdgeTrigger {
    let trigger = DockEdgeTrigger()
    trigger.onHover = { [weak self] inside in self?.edgeHovered(inside) }
    // A file brought to the edge, to drop on an app or a folder.
    trigger.onDragEnter = { [weak self] in
      self?.revealTask?.cancel()
      self?.reveal()
      self?.hideAfterDrag()
    }
    self.trigger = trigger
    return trigger
  }

  /// Tracking areas say nothing during a drag: a drag that brought the bar and then
  /// ended elsewhere would leave it out. Once the button is up, the usual check runs.
  private func hideAfterDrag() {
    hideTask?.cancel()
    hideTask = Task { [weak self] in
      while !Task.isCancelled, NSEvent.pressedMouseButtons & 1 != 0 {
        try? await Task.sleep(for: .milliseconds(300))
      }
      guard !Task.isCancelled else { return }
      self?.scheduleHide()
    }
  }

  private func edgeHovered(_ inside: Bool) {
    guard autoHides else { return }
    guard inside else {
      revealTask?.cancel()
      scheduleHide()
      return
    }
    hideTask?.cancel()
    guard isTucked else { return }
    let wait = DockAutoHide.revealLead + settings.revealDelay
    revealTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(wait))
      guard !Task.isCancelled else { return }
      self?.reveal()
    }
  }

  /// Between the edge and the bar counts as on the dock: the band reaches the bar
  /// while it is out.
  private var isPointerOnDock: Bool {
    let point = NSEvent.mouseLocation
    if trigger?.frame.contains(point) == true { return true }
    guard let panel else { return false }
    // The window grows while the pointer is on the bar. Once the bar has heard it
    // leave, only the bar itself counts: a file dragged across it left the window
    // grown, and tracking areas say nothing during a drag (seen live, 23 Dec 2026).
    let frame = view.isHovering ? panel.frame : (restFrame ?? panel.frame)
    return frame.contains(point)
  }

  /// Hides the bar once the pointer has left the dock, after DockFix's 40 ms and the
  /// chosen delay. A menu, a drag or something opened from the dock keeps it out: it
  /// looks again every half second until that is over.
  func scheduleHide() {
    guard autoHides, !isTucked else { return }
    hideTask?.cancel()
    let wait = DockAutoHide.hideLead + settings.hideDelay
    hideTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(wait))
      while !Task.isCancelled, let self {
        let held = self.view.isBusy || self.holdsOpen()
        // On the dock and nothing open: its tracking areas tell when the pointer goes.
        if !held, self.isPointerOnDock { return }
        if !held { break }
        try? await Task.sleep(for: .milliseconds(500))
      }
      guard !Task.isCancelled else { return }
      self?.tuck()
    }
  }

  private func reveal() {
    guard autoHides, isTucked, fullScreenPresence != .never, let panel, let screen else {
      return
    }
    hideTask?.cancel()
    isTucked = false
    updateSideFrame()
    let geometry = DockGeometry(settings: settings, tiles: tiles, screen: screen.frame)
    let target = isExpanded ? geometry.expandedFrame : geometry.restFrame
    panel.setFrame(DockAutoHide.tuckedFrame(target, edge: settings.edge, screen: screen.frame), display: true)
    panel.orderFrontRegardless()
    placeTrigger(rest: geometry.restFrame, screen: screen.frame)
    let duration = DockAutoHide.duration(DockAutoHide.revealDuration, speed: settings.revealSpeed)
    slide(panel, to: target, duration: duration, timing: .easeOut) { [weak self] in
      // The pointer may have gone while the bar came.
      if self?.isPointerOnDock == false { self?.scheduleHide() }
    }
  }

  private func tuck() {
    guard autoHides, !isTucked, let panel, let screen else { return }
    revealTask?.cancel()
    isTucked = true
    let target = DockAutoHide.tuckedFrame(panel.frame, edge: settings.edge, screen: screen.frame)
    let duration = DockAutoHide.duration(DockAutoHide.hideDuration, speed: settings.hideSpeed)
    slide(panel, to: target, duration: duration, timing: .easeIn) { [weak self] in
      guard let self, self.isTucked else { return }
      panel.orderOut(nil)
      self.isExpanded = false
    }
    let geometry = DockGeometry(settings: settings, tiles: tiles, screen: screen.frame)
    placeTrigger(rest: geometry.restFrame, screen: screen.frame)
  }

  private func slide(
    _ panel: NSPanel, to target: CGRect, duration: Double, timing: CAMediaTimingFunctionName,
    then: @escaping @MainActor () -> Void
  ) {
    isSliding = true
    let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    NSAnimationContext.runAnimationGroup { context in
      context.duration = still ? 0 : duration
      context.timingFunction = CAMediaTimingFunction(name: timing)
      panel.animator().setFrame(target, display: true)
    } completionHandler: {
      Task { @MainActor [weak self] in
        self?.isSliding = false
        then()
        self?.refresh()
      }
    }
  }

  private func setExpanded(_ expanded: Bool) {
    guard expanded != isExpanded else { return }
    isExpanded = expanded
    refresh()
  }

  /// The bar's resting frame on screen, for tests through Accessibility and the module.
  var restFrame: CGRect? {
    guard let screen else { return nil }
    return DockGeometry(settings: settings, tiles: tiles, screen: screen.frame).restFrame
  }
}

// MARK: Icons

extension DockBarController {
  private func icon(for tile: DockTile, pixels: CGFloat) -> CGImage? {
    switch tile.kind {
    case .app(let bundleID):
      activityIcon(bundleID: bundleID, pixels: pixels)
        ?? icons.appIcon(bundleID: bundleID, pixels: pixels, gray: tile.iconIsGray)
    case .trash: icons.trashIcon(full: trashIsFull, pixels: pixels)
    case .folder(let path), .diskImage(let path), .file(let path): icons.fileIcon(path: path, pixels: pixels)
    case .window(_, let bundleID): icons.windowIcon(bundleID: bundleID, pixels: pixels)
    case .link(let url): icons.linkIcon(url: url, pixels: pixels)
    case .appFolder(_, let apps): icons.appFolderIcon(apps: apps, pixels: pixels)
    case .divider, .widget, .spacer: nil
    }
  }
}

// MARK: Screens

extension DockBarController {
  private func updateSideFrame() {
    let isOut = panel != nil && fullScreenPresence != .never && !(autoHides && isTucked)
    let frame = isOut && settings.edge != .bottom ? restFrame : nil
    guard frame != sideFrame else { return }
    sideFrame = frame
    onSideFrameChange?(frame)
  }

  /// The screen the bar is on; the one with the menu bar when its own is gone.
  private var screen: NSScreen? {
    NSScreen.screens.first { DockDisplays.displayID(of: $0) == screenID } ?? NSScreen.screens.first
  }

  /// The screen for the settings, and the bands at the other screens' edges while the
  /// pointer can move the bar.
  private func chooseScreen() {
    let screens = DockDisplays.screens
    let choice = settings.screen
    screenID = DockDisplays.choose(choice.display, chosen: choice.uuid, current: screenID, screens: screens)?.id
    guard DockDisplays.follows(choice.display, chosen: choice.uuid, screens: screens), fullScreenPresence != .never
    else {
      switcher.removeAll()
      return
    }
    switcher.place(
      DockDisplays.bands(edge: settings.edge, current: screenID, screens: screens),
      overFullScreen: settings.joinsFullScreen)
  }

  /// The pointer stayed on another screen's edge: the bar goes there, sliding in when
  /// it hides by itself.
  private func move(toScreen id: CGDirectDisplayID) {
    guard id != screenID else { return }
    screenID = id
    isExpanded = false
    if autoHides {
      isTucked = true
      panel?.orderOut(nil)
      refresh()
      reveal()
    } else {
      refresh()
    }
  }
}

// MARK: Full screen

extension DockBarController {
  private func currentFullScreenPresence() -> DockFullScreen? {
    guard settings.checksFullScreen, FullScreenSpace.isShowingNow() else { return nil }
    return settings.fullScreenPresence(for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
  }

  /// The desktop changed: read now, and again once the switching animation has ended.
  func desktopChanged() {
    checkFullScreen()
    fullScreenTask?.cancel()
    fullScreenTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(700))
      guard !Task.isCancelled else { return }
      self?.checkFullScreen()
    }
  }

  /// Read again when the desktop or the front app changes. Entering a full-screen app
  /// the bar goes at once, without sliding.
  func checkFullScreen() {
    let presence = currentFullScreenPresence()
    guard presence != fullScreenPresence else { return }
    let autoHid = autoHides
    fullScreenPresence = presence
    if autoHides != autoHid { autoHideChanged(animated: false) }
    refresh()
  }
}
