// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import SwiftUI

/// Where an open island stands: flush with the screen edge, or beside Tsukumo's dock
/// when that is on the same edge and would cover it. Pure, so it is tested.
enum EdgeIslandPlacement {
  static let gapBesideDock: CGFloat = 6

  /// How far from the edge the island starts; 0 with no dock in its way.
  static func inset(side: EdgeSide, screen: CGRect, island: CGRect, dock: CGRect?) -> CGFloat {
    guard let dock, screen.intersects(dock), dock.minY < island.maxY, dock.maxY > island.minY else { return 0 }
    switch side {
    case .left: return dock.midX < screen.midX ? dock.maxX - screen.minX + gapBesideDock : 0
    case .right: return dock.midX > screen.midX ? screen.maxX - dock.minX + gapBesideDock : 0
    }
  }

  /// The island's lowest point for a `position` from 0 (top) to 1 (bottom).
  static func originY(position: Double, height: CGFloat, visible: CGRect) -> CGFloat {
    visible.maxY - height - (visible.height - height) * position
  }

  /// The reverse, where an island was dropped; near the middle it is the middle.
  static func position(originY: CGFloat, height: CGFloat, visible: CGRect) -> Double {
    let room = visible.height - height
    guard room > 0 else { return 0.5 }
    let position = min(max(Double((visible.maxY - height - originY) / room), 0), 1)
    return abs(position - 0.5) < 0.05 ? 0.5 : position
  }

  /// The edge nearer to an island dropped at `midX`.
  static func side(midX: CGFloat, screen: CGRect) -> EdgeSide { midX < screen.midX ? .left : .right }

  /// The strip on the edge that opens the island, level with it.
  static func trigger(side: EdgeSide, island: CGRect, visible: CGRect, screen: CGRect, share: CGFloat) -> CGRect {
    let height = visible.height * share
    let lowest = min(max(island.midY - height / 2, visible.minY), visible.maxY - height)
    return CGRect(x: side == .left ? screen.minX : screen.maxX - 1, y: lowest, width: 1, height: height)
  }

  static func offset(_ island: CGRect, side: EdgeSide, by inset: CGFloat) -> CGRect {
    island.offsetBy(dx: side == .left ? inset : -inset, dy: 0)
  }

  /// The island and the space up to the edge: the way the pointer goes, from the edge
  /// that opened the island, over the dock, to the island.
  static func reach(_ island: CGRect, side: EdgeSide, screen: CGRect) -> CGRect {
    side == .left
      ? CGRect(x: screen.minX, y: island.minY, width: island.maxX - screen.minX, height: island.height)
      : CGRect(x: island.minX, y: island.minY, width: screen.maxX - island.minX, height: island.height)
  }
}

/// An island on a screen edge (DESIGN.md §2.1.2): a 1 pt invisible strip on the
/// edge reveals it when the pointer rests there; it hides once the pointer leaves.
/// Idle cost: two tracking areas, nothing else.
@MainActor
final class EdgeIslandController {
  static let revealDelay: Duration = .milliseconds(180)
  static let buildDelay: Duration = .milliseconds(60)
  static let hideDelay: Duration = .milliseconds(450)
  /// Share of the screen height the trigger strip covers, centred on the island.
  static let triggerHeight: CGFloat = 0.4

  let model: EdgeIslandModel
  private let catalog: WidgetCatalog
  private var trigger: NSPanel?
  private var panel: NSPanel?
  private var pending: Task<Void, Never>?
  private(set) var isShown = false
  private var isPointerInside = false
  private var typingGraceUsed = false
  private var holdsUntil: ContinuousClock.Instant?
  /// After a drag or a click inside, hover events may never come: the real
  /// pointer position decides until it leaves the island.
  private var followsPointer = false
  /// Clicks inside the island while it is shown (local monitor: our own events only).
  private var clickMonitor: Any?
  /// Opened with the island's shortcut, away from the pointer: it stays until the
  /// shortcut again, a click elsewhere, or the pointer passing over it and leaving.
  private var openedByKeyboard = false
  /// Clicks in other apps, only while opened by the shortcut.
  private var outsideClickMonitor: Any?
  private var dragMonitor: FileDragMonitor?
  /// Width of the band along the edge where a dragged file opens the island.
  static let dragBand: CGFloat = 48

  /// Band along the edge, as tall as the island, where a dragged file opens it.
  private var dragZone: CGRect {
    guard let screen = NSScreen.screens.first else { return .zero }
    let frame = shownFrame(on: screen)
    let originX = model.side == .left ? screen.frame.minX : screen.frame.maxX - Self.dragBand
    return CGRect(x: originX, y: frame.minY, width: Self.dragBand, height: frame.height)
  }
  var isPinned = false {
    didSet {
      if isPinned { show() } else { scheduleHide() }
    }
  }
  /// "Don't open while typing" for the edge (Settings → Islands).
  var waitsForTyping = true
  /// Tsukumo's dock on a side edge, if it is out there.
  var sideDockFrame: CGRect? {
    didSet { if sideDockFrame != oldValue { dockMoved() } }
  }
  /// How high on its edge the island is: 0 at the top, 1 at the bottom.
  var position = 0.5
  /// Dropped after a drag: the edge and the height it was left at.
  var onDrop: ((EdgeSide, Double) -> Void)?
  private let drag = IslandDrag()
  /// The movement out, once the widgets are built.
  private var opening: Task<Void, Never>?
  /// Where the pointer holds the island, from its lower left corner.
  private var grip = CGSize.zero
  private let looks: IslandLooks
  /// How far from the edge the open island stands, to leave room for the dock.
  private var inset: CGFloat = 0
  /// The island came out or went back: the strip beside the notch follows it.
  var onShownChange: (() -> Void)?

  init(model: EdgeIslandModel, catalog: WidgetCatalog, looks: IslandLooks) {
    self.model = model
    self.catalog = catalog
    self.looks = looks
    drag.onBegin = { [weak self] in self?.dragBegan(at: $0) }
    drag.onMove = { [weak self] in self?.dragMoved(to: $0) }
    drag.onEnd = { [weak self] in self?.dragEnded() }
  }

  /// Builds the windows; `invalidate()` removes them.
  func install(resources: ResourceBag) {
    // A file dragged towards the edge opens the island before the pointer reaches
    // it: on the edge itself macOS would switch Space during the drag.
    dragMonitor = FileDragMonitor(
      resources: resources,
      hotZone: { [weak self] in self?.dragZone ?? .zero },
      onEnter: { [weak self] in self?.revealForDrag() },
      // The drag is over: no need to wait the usual delay to check.
      onEnd: { [weak self] in self?.scheduleHide(after: .milliseconds(120)) }
    )
    trigger = makeTrigger()
    panel = makePanel()
    layout()
    if isPinned { show() }
  }

  func invalidate() {
    pending?.cancel()
    opening?.cancel()
    drag.cancel()
    removeOutsideClickMonitor()
    if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
    clickMonitor = nil
    dragMonitor?.invalidate()
    dragMonitor = nil
    trigger?.close()
    panel?.close()
    trigger = nil
    panel = nil
    isShown = false
    model.isBuilt = false
  }

  /// Screen of the menu bar; recomputed when screens change.
  func layout() {
    guard let screen = NSScreen.screens.first else { return }
    layoutTrigger(on: screen)
    if !drag.isDragging { panel?.setFrame(shownFrame(on: screen), display: false) }
  }

  private func layoutTrigger(on screen: NSScreen) {
    let strip = EdgeIslandPlacement.trigger(
      side: model.side, island: edgeFrame(on: screen), visible: screen.visibleFrame, screen: screen.frame,
      share: Self.triggerHeight)
    trigger?.setFrame(strip, display: false)
  }

  // MARK: Showing and hiding

  /// Builds the widgets and lays them out, unseen: the movement starts on a frame with
  /// nothing else to do.
  private func prepare() {
    guard !model.isBuilt else { return }
    model.isBuilt = true
    panel?.contentView?.layoutSubtreeIfNeeded()
  }

  /// The pointer left the edge before the island came out.
  private func discard() {
    if !isShown, panel?.isVisible != true { model.isBuilt = false }
  }

  func show() {
    pending?.cancel()
    guard !isShown, let panel, let screen = NSScreen.screens.first else { return }
    isShown = true
    inset = dockInset(on: screen)
    panel.setFrame(shownFrame(on: screen), display: false)
    panel.orderFrontRegardless()
    clickMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
    ) { [weak self] event in
      let isOurs = MainActor.assumeIsolated { () -> Bool in
        guard let self, let panel = self.panel, event.window === panel || self.drag.isDragging else { return false }
        if event.type == .leftMouseDown {
          // A drag may start from here (a file taken from the Shelf).
          self.followsPointer = true
          self.scheduleHide()
        }
        return self.drag.handle(event, in: panel)
      }
      return isOurs ? nil : event
    }
    let wasBuilt = model.isBuilt
    prepare()
    opening = Task { [weak self] in
      if !wasBuilt { try? await Task.sleep(for: .milliseconds(16)) }
      guard !Task.isCancelled, let self, isShown else { return }
      let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.8)) {
        self.model.isRevealed = true
      }
      onShownChange?()
    }
  }

  /// Out for a few seconds even with the pointer elsewhere: to show what was just added.
  func showForAMoment() {
    holdsUntil = .now.advanced(by: .seconds(4))
    show()
    scheduleHide()
  }

  func hide() {
    pending?.cancel()
    holdsUntil = nil
    guard isShown, let panel else { return }
    isShown = false
    opening?.cancel()
    drag.cancel()
    model.isMoving = false
    removeOutsideClickMonitor()
    if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
    clickMonitor = nil
    if panel.isKeyWindow { panel.resignKey() }
    model.board.isEditing = false
    model.board.showsLibrary = false
    withAnimation(.spring(response: 0.38, dampingFraction: 1)) {
      model.isRevealed = false
    }
    onShownChange?()
    // The window leaves once the island is back in the edge.
    pending = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(420))
      guard !Task.isCancelled, let self, !isShown else { return }
      panel.orderOut(nil)
      model.isBuilt = false
    }
  }

  /// The island's shortcut: opens it, or closes it if it is open.
  func toggleFromKeyboard() {
    if isShown, !isPinned {
      hide()
      return
    }
    show()
    pending?.cancel()
    guard !isPinned, outsideClickMonitor == nil else { return }
    openedByKeyboard = true
    // Global monitors see only other apps' events: a click in the island is not one.
    let clickedElsewhere: (NSEvent) -> Void = { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, !self.model.isBusy else { return }
        self.hide()
      }
    }
    outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown], handler: clickedElsewhere)
  }

  private func removeOutsideClickMonitor() {
    openedByKeyboard = false
    if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
    outsideClickMonitor = nil
  }

  /// Opened by a drag: tracking areas say nothing until it ends, so the island
  /// checks where the pointer is (every 450 ms, only in this state) and leaves
  /// once the drag is over and the pointer is elsewhere.
  private func revealForDrag() {
    followsPointer = true
    show()
    scheduleHide()
  }

  private var isPointerOverPanel: Bool {
    guard let panel, isShown else { return false }
    var area = panel.frame
    // On its way from the edge, over the dock, the pointer is still coming.
    if followsPointer, inset > 0, let screen = NSScreen.screens.first {
      area = EdgeIslandPlacement.reach(area, side: model.side, screen: screen.frame)
    }
    return area.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
  }

  private func scheduleHide(after delay: Duration = hideDelay) {
    pending?.cancel()
    pending = Task { [weak self] in
      let held = self?.holdsUntil.map { ContinuousClock.now.duration(to: $0) } ?? .zero
      try? await Task.sleep(for: max(delay, held))
      guard !Task.isCancelled, let self else { return }
      if isPinned || model.isBusy || openedByKeyboard { return }
      // During a drag the pointer's real position decides, checked again later.
      if NSEvent.pressedMouseButtons != 0 {
        scheduleHide()
        return
      }
      if followsPointer, isPointerOverPanel {
        // Still over the island: if the tracking area knows it, it will report
        // the exit and polling stops; if not (opened by a drag), keep checking.
        if !isPointerInside { scheduleHide() }
        return
      }
      followsPointer = false
      // The real position, not the last hover event: a drag that left the island
      // (a file taken from the Shelf) never reported the exit.
      if isPointerOverPanel { return }
      // Typing in a note: the island waits a little longer before leaving.
      if panel?.isKeyWindow == true, panel?.firstResponder is NSTextView, !typingGraceUsed {
        typingGraceUsed = true
        try? await Task.sleep(for: .seconds(1.5))
        guard !Task.isCancelled, !isPointerInside else { return }
      }
      hide()
    }
  }

  private func triggerHovered(_ inside: Bool) {
    pending?.cancel()
    // Leaving the edge cancelled the island's own check too: one that came out under a
    // still pointer, which then went straight elsewhere without crossing it, stayed out
    // for good (23 Dec 2026). The check starts again.
    if !inside, isShown, !isPointerInside { scheduleHide() }
    guard inside, !isShown else {
      discard()
      return
    }
    pending = Task { [weak self] in
      // Built within the wait, not after it: past the first moment, so a pointer that
      // only crosses the edge builds nothing.
      let start = ContinuousClock.now
      try? await Task.sleep(for: Self.buildDelay)
      guard !Task.isCancelled else { return }
      self?.prepare()
      try? await Task.sleep(until: start + Self.revealDelay)
      // While typing it waits for the keys to rest, as long as the pointer stays.
      while !Task.isCancelled, self?.waitsForTyping == true,
        let wait = TypingGuard.wait(sinceLastKey: TypingGuard.secondsSinceLastKey)
      {
        try? await Task.sleep(for: .seconds(wait))
      }
      guard !Task.isCancelled, let self else { return }
      show()
      // The island came out under a pointer that stood still: its tracking area reports
      // nothing until the pointer moves inside, and a quick flick away may never
      // report the exit. The real position decides until the area takes over.
      followsPointer = true
      scheduleHide()
    }
  }

  private func panelHovered(_ inside: Bool) {
    isPointerInside = inside
    // Opened by the shortcut and reached by the pointer: from now on it behaves as
    // if opened by hovering, and leaving closes it.
    if inside, openedByKeyboard { removeOutsideClickMonitor() }
    // Ordinary hover again: the tracking area is back in charge.
    followsPointer = false
    if inside { typingGraceUsed = false }
    if inside { pending?.cancel() } else { scheduleHide() }
  }

  /// When editing ends with the pointer outside, the island may hide again.
  func busyChanged() {
    if !model.isBusy, !isPointerInside { scheduleHide() }
  }

  // MARK: Windows

  private func shownFrame(on screen: NSScreen) -> CGRect {
    EdgeIslandPlacement.offset(edgeFrame(on: screen), side: model.side, by: inset)
  }

  private func dockInset(on screen: NSScreen) -> CGFloat {
    EdgeIslandPlacement.inset(
      side: model.side, screen: screen.frame, island: edgeFrame(on: screen), dock: sideDockFrame)
  }

  /// The dock came, went or changed size with the island open. One that hides by itself
  /// goes as the pointer moves onto the island: the island stays where it is, or it
  /// would slip away from under the pointer.
  private func dockMoved() {
    guard isShown, !drag.isDragging, let screen = NSScreen.screens.first else { return }
    let wanted = dockInset(on: screen)
    let new = isPinned ? wanted : max(inset, wanted)
    guard new != inset else { return }
    inset = new
    panel?.setFrame(shownFrame(on: screen), display: true)
  }

  /// Flush with the screen edge.
  private func edgeFrame(on screen: NSScreen) -> CGRect {
    let size = EdgeIslandView.panelSize
    let visible = screen.visibleFrame
    // Flush with the screen edge: the island grows out of it.
    let originX = model.side == .left ? screen.frame.minX : screen.frame.maxX - size.width
    let originY = EdgeIslandPlacement.originY(position: position, height: size.height, visible: visible)
    return CGRect(x: originX, y: originY, width: size.width, height: size.height).integral
  }

  private func makeTrigger() -> NSPanel {
    let panel = IslandPanel.make()
    panel.takesKeyboard = false
    let view = HoverView()
    view.onHover = { [weak self] in self?.triggerHovered($0) }
    // A file dragged to the edge opens the island right away, to drop it on a widget.
    view.onDragEnter = { [weak self] in self?.revealForDrag() }
    panel.contentView = view
    panel.orderFrontRegardless()
    return panel
  }

  private func makePanel() -> NSPanel {
    let panel = IslandPanel.make()
    let hover = IslandPanel.host(EdgeIslandView(model: model, catalog: catalog, looks: looks)) { [weak self] in
      self?.panelHovered($0)
    }
    panel.contentView = hover
    return panel
  }
}

// MARK: Moving

extension EdgeIslandController {
  /// Held long enough: the island comes off the edge, in edit mode, and follows the pointer.
  private func dragBegan(at point: CGPoint) {
    guard let panel else { return }
    pending?.cancel()
    grip = CGSize(width: point.x - panel.frame.minX, height: point.y - panel.frame.minY)
    model.board.showsLibrary = false
    model.board.isEditing = true
    withAnimation(.snappy(duration: 0.2)) { model.isMoving = true }
  }

  private func dragMoved(to point: CGPoint) {
    guard let panel, let screen = NSScreen.screens.first else { return }
    let size = panel.frame.size
    let area = screen.visibleFrame
    let originX = min(max(point.x - grip.width, screen.frame.minX), screen.frame.maxX - size.width)
    let originY = min(max(point.y - grip.height, area.minY), max(area.maxY - size.height, area.minY))
    panel.setFrameOrigin(CGPoint(x: originX, y: originY))
  }

  private func dragEnded() {
    guard let panel, let screen = NSScreen.screens.first else { return }
    let frame = panel.frame
    onDrop?(
      EdgeIslandPlacement.side(midX: frame.midX, screen: screen.frame),
      EdgeIslandPlacement.position(originY: frame.minY, height: frame.height, visible: screen.visibleFrame))
  }

  /// To its place after a move, its own or the other island's.
  func settle() {
    guard let panel, let screen = NSScreen.screens.first else { return }
    layoutTrigger(on: screen)
    inset = isShown ? dockInset(on: screen) : 0
    let target = shownFrame(on: screen)
    let model = model
    guard isShown else {
      panel.setFrame(target, display: false)
      model.isMoving = false
      return
    }
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    NSAnimationContext.runAnimationGroup { context in
      context.duration = reduceMotion ? 0 : 0.22
      context.timingFunction = CAMediaTimingFunction(name: .easeOut)
      panel.animator().setFrame(target, display: true)
    } completionHandler: {
      Task { @MainActor in withAnimation(.snappy(duration: 0.2)) { model.isMoving = false } }
    }
  }
}
