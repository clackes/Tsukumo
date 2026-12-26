// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// Press and hold on an island, then drag it: fed with the mouse events of the island's
/// own window by its controller. Nothing runs until the mouse goes down inside.
@MainActor
final class IslandDrag {
  static let holdDelay: Duration = .milliseconds(450)
  /// Moving further than this before the hold is a click, a scroll or a widget's drag.
  static let slop: CGFloat = 4

  /// The hold is complete: the island comes loose.
  var onBegin: ((CGPoint) -> Void)?
  var onMove: ((CGPoint) -> Void)?
  var onEnd: (() -> Void)?
  private(set) var isDragging = false
  private var start: CGPoint?
  private var hold: Task<Void, Never>?
  private let holdDelay: Duration
  /// The real pointer and button; tests give their own.
  private let pointer: () -> CGPoint
  private let isPressed: () -> Bool

  init(
    holdDelay: Duration = holdDelay, pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation },
    isPressed: @escaping () -> Bool = { NSEvent.pressedMouseButtons & 1 == 1 }
  ) {
    self.holdDelay = holdDelay
    self.pointer = pointer
    self.isPressed = isPressed
  }

  func cancel() {
    hold?.cancel()
    hold = nil
    start = nil
    isDragging = false
  }

  /// True when the event was the drag's and nobody else should see it.
  func handle(_ event: NSEvent, in panel: NSPanel) -> Bool {
    let point = pointer()
    switch event.type {
    case .leftMouseDown:
      cancel()
      guard event.clickCount == 1, !event.modifierFlags.contains(.control), !Self.needsHold(event, in: panel) else {
        return false
      }
      start = point
      hold = Task { [weak self, weak panel] in
        try? await Task.sleep(for: self?.holdDelay ?? Self.holdDelay)
        guard !Task.isCancelled, let self, let panel, self.start != nil, self.isPressed() else {
          return
        }
        self.begin(like: event, in: panel)
      }
      return false
    case .leftMouseDragged:
      if isDragging {
        onMove?(point)
        return true
      }
      if let start, hypot(point.x - start.x, point.y - start.y) > Self.slop { cancel() }
      return false
    case .leftMouseUp:
      let was = isDragging
      cancel()
      if was { onEnd?() }
      return was
    default:
      return false
    }
  }

  private func begin(like event: NSEvent, in panel: NSPanel) {
    isDragging = true
    // The control under the pointer sees its press end far away, so it does not act.
    if let release = NSEvent.mouseEvent(
      with: .leftMouseUp, location: CGPoint(x: -10_000, y: -10_000), modifierFlags: [],
      timestamp: event.timestamp, windowNumber: panel.windowNumber, context: nil, eventNumber: event.eventNumber,
      clickCount: 1, pressure: 0)
    {
      panel.sendEvent(release)
    }
    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    onBegin?(pointer())
  }

  /// Text and sliders use a long press themselves.
  private static func needsHold(_ event: NSEvent, in panel: NSPanel) -> Bool {
    var view = panel.contentView?.hitTest(event.locationInWindow)
    while let current = view {
      if current is NSText || current is NSTextField || current is NSSlider || current is NSScroller { return true }
      view = current.superview
    }
    return false
  }
}
