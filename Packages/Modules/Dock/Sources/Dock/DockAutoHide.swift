// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit

/// Auto-hide (DESIGN.md §2.2.3), timed on DockFix's: the bar starts to come about
/// 100 ms after the pointer reaches the edge and is in 150 ms later, eased out; it
/// starts to go about 40 ms after the pointer leaves and is gone 100 ms later, eased in.
enum DockAutoHide {
  static let revealLead = 0.1
  static let revealDuration = 0.15
  static let hideLead = 0.04
  static let hideDuration = 0.1
  /// A slide's length at `speed` (DockFix's 0.25× to instant): the top of the range
  /// is instant.
  static func duration(_ base: Double, speed: Double) -> Double {
    speed >= DockSettings.speedRange.upperBound ? 0 : base / max(speed, DockSettings.speedRange.lowerBound)
  }

  /// The band at the screen edge, along the bar, that brings the bar back, as deep as
  /// the reveal sensitivity. While the bar is out the band reaches up to it, so a
  /// pointer between the bar and the edge is still on the dock, but covers no more
  /// than 3 pt of the bar, however wide the sensitivity.
  static func triggerFrame(
    edge: DockEdge, screen: CGRect, bar rest: CGRect, distance: Double, revealed: Bool,
    sensitivity: Double = DockSettings().revealSensitivity
  ) -> CGRect {
    let depth = revealed ? max(distance, min(sensitivity, 3)) : sensitivity
    return switch edge {
    case .bottom: CGRect(x: rest.minX, y: screen.minY, width: rest.width, height: depth)
    case .left: CGRect(x: screen.minX, y: rest.minY, width: depth, height: rest.height)
    case .right: CGRect(x: screen.maxX - depth, y: rest.minY, width: depth, height: rest.height)
    }
  }

  /// On every desktop, still during Mission Control; over full-screen apps only when the
  /// dock goes there.
  static func behavior(overFullScreen: Bool) -> NSWindow.CollectionBehavior {
    overFullScreen
      ? [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
      : [.canJoinAllSpaces, .stationary, .ignoresCycle]
  }

  /// Where the bar slides from and to: the same frame, just past the screen edge.
  static func tuckedFrame(_ frame: CGRect, edge: DockEdge, screen: CGRect) -> CGRect {
    switch edge {
    case .bottom: frame.offsetBy(dx: 0, dy: screen.minY - frame.maxY - 1)
    case .left: frame.offsetBy(dx: screen.minX - frame.maxX - 1, dy: 0)
    case .right: frame.offsetBy(dx: screen.maxX - frame.minX + 1, dy: 0)
    }
  }
}

/// The band at the edge while the dock hides: a transparent panel that only notices
/// the pointer (a tracking area, no global monitor) and a file dragged to the edge.
@MainActor
final class DockEdgeTrigger {
  private let panel: NSPanel
  private let view = DockEdgeView()

  var onHover: ((Bool) -> Void)? {
    get { view.onHover }
    set { view.onHover = newValue }
  }

  var onDragEnter: (() -> Void)? {
    get { view.onDragEnter }
    set { view.onDragEnter = newValue }
  }

  var frame: CGRect { panel.frame }

  init() {
    panel = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.level = SurfaceLevel.dock.windowLevel
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.isMovable = false
    panel.collectionBehavior = DockAutoHide.behavior(overFullScreen: false)
    panel.contentView = view
  }

  /// As the bar's: on every desktop, over full-screen apps when the dock goes there.
  func setOverFullScreen(_ over: Bool) {
    let behavior = DockAutoHide.behavior(overFullScreen: over)
    if panel.collectionBehavior != behavior { panel.collectionBehavior = behavior }
  }

  func place(_ frame: CGRect) {
    if panel.frame != frame { panel.setFrame(frame, display: false) }
    if !panel.isVisible { panel.orderFrontRegardless() }
  }

  func remove() {
    panel.orderOut(nil)
    panel.close()
  }
}

final class DockEdgeView: NSView {
  var onHover: ((Bool) -> Void)?
  /// Tracking areas are silent during a drag: a file brought to the edge comes here.
  var onDragEnter: (() -> Void)? {
    didSet {
      if onDragEnter == nil { unregisterDraggedTypes() } else { registerForDraggedTypes([.fileURL, .URL]) }
    }
  }
  private var area: NSTrackingArea?

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let area { removeTrackingArea(area) }
    let area = NSTrackingArea(
      rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
    addTrackingArea(area)
    self.area = area
  }

  override func mouseEntered(with event: NSEvent) { onHover?(true) }
  override func mouseExited(with event: NSEvent) { onHover?(false) }

  override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
    onDragEnter?()
    return []
  }
}

/// Whether a tile's menu is open, and when it closes.
@MainActor
final class DockMenuWatcher: NSObject, NSMenuDelegate {
  private(set) var isOpen = false
  var onClose: (() -> Void)?

  func menuWillOpen(_ menu: NSMenu) { isOpen = true }

  func menuDidClose(_ menu: NSMenu) {
    isOpen = false
    onClose?()
  }
}
