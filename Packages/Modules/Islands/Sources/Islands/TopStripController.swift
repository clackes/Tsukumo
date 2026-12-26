// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import SwiftUI

/// The strip beside the notch (DESIGN.md §2.1.9). It has no trigger of its own: the menu
/// bar above it and the windows' toolbars below are where the pointer works all day. It
/// comes out with the edge islands (or always, with "Always visible") and stays while the
/// pointer is over it or it is being edited. Idle cost: one tracking area while it is out.
@MainActor
final class TopStripController {
  static let hideDelay: Duration = .milliseconds(450)

  let model: TopStripModel
  private let catalog: WidgetCatalog
  private var panel: NSPanel?
  private var pending: Task<Void, Never>?
  private var opening: Task<Void, Never>?
  private(set) var isShown = false
  private var isPointerInside = false
  /// Takes the timer's card away after a while (`showTimerFinished`).
  private var cardDismissal: Task<Void, Never>?
  static let cardDuration: Duration = .seconds(12)
  /// An edge island is out: the strip comes with it.
  var followsIsland = false {
    didSet { update() }
  }
  var isPinned = false {
    didSet { update() }
  }

  /// Where along the menu bar the user put it.
  var spot = StripSpot()
  var onDrop: ((StripSpot) -> Void)?
  private let drag = IslandDrag()
  private var gripX: CGFloat = 0
  private let looks: IslandLooks
  /// The strip's own mouse events, while it is out.
  private var pressMonitor: Any?

  init(model: TopStripModel, catalog: WidgetCatalog, looks: IslandLooks) {
    self.model = model
    self.catalog = catalog
    self.looks = looks
    drag.onBegin = { [weak self] in self?.dragBegan(at: $0) }
    drag.onMove = { [weak self] in self?.dragMoved(to: $0) }
    drag.onEnd = { [weak self] in self?.dragEnded() }
  }

  func install(resources: ResourceBag) {
    panel = makePanel()
    observeLayout()
    update()
  }

  func invalidate() {
    pending?.cancel()
    pending = nil
    cardDismissal?.cancel()
    cardDismissal = nil
    model.finishedTimer = nil
    stopWatchingPresses()
    panel?.close()
    panel = nil
    isShown = false
    opening?.cancel()
    model.isRevealed = false
    model.isBuilt = false
  }

  /// Out while an island is, while pinned, edited or under the pointer; it leaves a
  /// moment after the last of them ends.
  func update() {
    if followsIsland || isPinned || model.board.isBusy || isPointerInside || model.finishedTimer != nil {
      pending?.cancel()
      show()
      return
    }
    // Already leaving: the task that takes the window away must run.
    guard isShown else { return }
    pending?.cancel()
    pending = Task { [weak self] in
      try? await Task.sleep(for: Self.hideDelay)
      guard !Task.isCancelled, let self else { return }
      // The real position: a hover event may be missing after a drag or a menu.
      if let panel, panel.frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation) { return }
      hide()
    }
  }

  /// Screens changed, or the strip's size did.
  func layout() {
    guard !drag.isDragging, let panel, let frame = shownFrame() else { return }
    if panel.frame != frame { panel.setFrame(frame, display: true) }
  }

  private func shownFrame() -> CGRect? {
    guard let screen = NSScreen.screens.first else { return nil }
    let menuBar = max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY)
    return TopStripGeometry.frame(
      size: model.panelSize(in: catalog), screen: screen.frame, menuBarHeight: menuBar,
      notch: Self.notch(of: screen), spot: spot)
  }

  private static func notch(of screen: NSScreen) -> ClosedRange<CGFloat>? {
    guard let left = screen.auxiliaryTopLeftArea?.maxX, let right = screen.auxiliaryTopRightArea?.minX, left <= right
    else { return nil }
    return left...right
  }

  // MARK: Moving

  /// Held long enough: edit mode, whose strip is wider, then it follows the pointer.
  private func dragBegan(at point: CGPoint) {
    guard let panel else { return }
    let share = (point.x - panel.frame.minX) / max(panel.frame.width, 1)
    model.board.showsLibrary = false
    model.board.isEditing = true
    let size = model.panelSize(in: catalog)
    gripX = size.width * share
    let frame = CGRect(x: point.x - gripX, y: panel.frame.maxY - size.height, width: size.width, height: size.height)
    panel.setFrame(frame.integral, display: true)
    dragMoved(to: point)
  }

  private func dragMoved(to point: CGPoint) {
    guard let panel, let screen = NSScreen.screens.first?.frame else { return }
    let originX = min(max(point.x - gripX, screen.minX), screen.maxX - panel.frame.width)
    panel.setFrameOrigin(CGPoint(x: originX, y: panel.frame.minY))
  }

  private func dragEnded() {
    guard let panel, let screen = NSScreen.screens.first else { return }
    spot = TopStripGeometry.spot(for: panel.frame, screen: screen.frame, notch: Self.notch(of: screen))
    onDrop?(spot)
    guard let target = shownFrame() else { return }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.22
      panel.animator().setFrame(target, display: true)
    }
  }

  private func watchPresses() {
    guard pressMonitor == nil else { return }
    pressMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
    ) { [weak self] event in
      let isOurs = MainActor.assumeIsolated { () -> Bool in
        guard let self, let panel = self.panel, event.window === panel || self.drag.isDragging else { return false }
        return self.drag.handle(event, in: panel)
      }
      return isOurs ? nil : event
    }
  }

  private func stopWatchingPresses() {
    drag.cancel()
    if let pressMonitor { NSEvent.removeMonitor(pressMonitor) }
    pressMonitor = nil
  }

  private func show() {
    guard !isShown, let panel else { return }
    isShown = true
    watchPresses()
    layout()
    panel.orderFrontRegardless()
    model.isBuilt = true
    panel.contentView?.layoutSubtreeIfNeeded()
    opening = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(16))
      guard !Task.isCancelled, let self, isShown else { return }
      let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.8)) {
        self.model.isRevealed = true
      }
    }
  }

  private func hide() {
    guard isShown, let panel else { return }
    isShown = false
    opening?.cancel()
    stopWatchingPresses()
    model.board.isEditing = false
    model.board.showsLibrary = false
    withAnimation(.spring(response: 0.38, dampingFraction: 1)) {
      model.isRevealed = false
    }
    pending = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(420))
      guard !Task.isCancelled, let self, !isShown else { return }
      panel.orderOut(nil)
      model.isBuilt = false
    }
  }

  /// The Timer reached zero: the strip comes out with its card for a few seconds, longer
  /// while the pointer is on it. Repeat starts the same duration again.
  func showTimerFinished(duration: TimeInterval, repeatTimer: @escaping () -> Void) {
    model.onRepeatTimer = { [weak self] in
      repeatTimer()
      self?.dismissTimerCard()
    }
    model.onDismissTimer = { [weak self] in self?.dismissTimerCard() }
    withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { model.finishedTimer = duration }
    update()
    cardDismissal?.cancel()
    cardDismissal = Task { [weak self] in
      try? await Task.sleep(for: Self.cardDuration)
      while !Task.isCancelled, self?.isPointerInside == true {
        try? await Task.sleep(for: .seconds(2))
      }
      guard !Task.isCancelled else { return }
      self?.dismissTimerCard()
    }
  }

  private func dismissTimerCard() {
    cardDismissal?.cancel()
    cardDismissal = nil
    guard model.finishedTimer != nil else { return }
    withAnimation(.spring(response: 0.38, dampingFraction: 1)) { model.finishedTimer = nil }
    update()
  }

  private func pointerMoved(inside: Bool) {
    isPointerInside = inside
    update()
  }

  /// Edit mode, the library and the widgets shown change the strip's size.
  private func observeLayout() {
    withObservationTracking {
      _ = model.panelSize(in: catalog)
      _ = model.board.isBusy
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self, self.panel != nil else { return }
        self.layout()
        self.update()
        self.observeLayout()
      }
    }
  }

  // MARK: Window

  private func makePanel() -> NSPanel {
    let panel = IslandPanel.make()
    let view = TopStripView(model: model, catalog: catalog, looks: looks)
    let menu: () -> NSMenu = { [weak self] in self?.menu() ?? NSMenu() }
    let hover: (Bool) -> Void = { [weak self] in self?.pointerMoved(inside: $0) }
    panel.contentView = IslandPanel.host(view, contextMenu: menu, onHover: hover)
    return panel
  }

  private func menu() -> NSMenu {
    let menu = NSMenu()
    let board = model.board
    menu.addItem(ActionMenuItem(String(localized: "Edit Widgets")) { board.isEditing = true })
    menu.addItem(ActionMenuItem(String(localized: "Add Widget…")) { board.showsLibrary = true })
    return menu
  }
}
