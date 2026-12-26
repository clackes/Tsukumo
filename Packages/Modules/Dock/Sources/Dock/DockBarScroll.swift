// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// DockFix's "Scroll" overflow: the icons keep their size and the tiles scroll inside a
/// bar as long as the room, with two fingers along the bar or a mouse's wheel. Pure, so
/// it is tested.
enum DockScroll {
  /// A wheel's line, in points.
  static let wheelLine = 10.0

  /// The offset after scrolling `delta` points toward the bar's end, within `0...range`.
  static func offset(_ current: Double, by delta: Double, range: Double) -> Double {
    min(max(current + delta, 0), max(range, 0))
  }

  /// How far an event scrolls the tiles toward the bar's end, or nil when it is not for
  /// the bar: along a bottom bar a trackpad's sideways swipe (its upward one is left to
  /// "Scroll up to reveal windows"), along a side bar its vertical one; a mouse's wheel
  /// either way. `dx` and `dy` are the content's movement, as AppKit reports it.
  static func delta(dx: Double, dy: Double, precise: Bool, edge: DockEdge) -> Double? {
    guard precise else {
      let line = abs(dx) > abs(dy) ? dx : dy
      return line == 0 ? nil : -line * wheelLine
    }
    let along = edge == .bottom ? dx : dy
    let across = edge == .bottom ? dy : dx
    guard along != 0, abs(along) > abs(across) else { return nil }
    return -along
  }
}

extension DockBarView {
  /// While the tiles scroll, keeps the offset within range and moves the tiles' start
  /// back by it; returns the visible bar's length, nil when nothing scrolls.
  func scrolledStart(restLength: Double) -> Double? {
    guard content.scrollRange > 0 else {
      scrollOffset = 0
      return nil
    }
    scrollOffset = min(scrollOffset, content.scrollRange)
    let visible = restLength - content.scrollRange
    restStart = (axes.mainLength - visible) / 2 - scrollOffset
    return visible
  }

  /// While the tiles scroll, hides what lies past the visible bar's ends (the window
  /// reaches the screen's edges); across the bar nothing is cut, for the magnification.
  func clipTiles(to visibleLength: Double?) {
    guard let host = tilesHost.layer else { return }
    guard let visibleLength else {
      host.mask = nil
      return
    }
    let mask = host.mask ?? CALayer()
    mask.backgroundColor = .black
    let axes = axes
    let across = content.edge == .bottom ? bounds.height : bounds.width
    mask.frame = axes.rect(
      main: (axes.mainLength - visibleLength) / 2, cross: 0, length: visibleLength, thickness: across)
    host.mask = mask
  }

  /// A scroll that moves the tiles; false when it is not one (left to the rest).
  func scrollTiles(with event: NSEvent) -> Bool {
    guard content.scrollRange > 0,
      let delta = DockScroll.delta(
        dx: Double(event.scrollingDeltaX), dy: Double(event.scrollingDeltaY),
        precise: event.hasPreciseScrollingDeltas, edge: content.edge)
    else { return false }
    scrollOffset = DockScroll.offset(scrollOffset, by: delta, range: content.scrollRange)
    if link == nil { relayout() }
    reportHoveredTile()
    return true
  }
}
