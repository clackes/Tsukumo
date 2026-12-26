// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// Where the bar goes on a screen. Pure, so the frames can be tested.
struct DockGeometry {
  /// The tiles the bar shows: all of them, or those that fit (DockOverflow).
  let tiles: [DockTile]
  /// The glass's length when it runs edge to edge (DockLook.fullWidth); nil when it
  /// fits the tiles.
  let barLength: Double?
  /// How much longer the tiles are than the bar when they scroll (DockOverflow.scroll);
  /// 0 when they fit or do not scroll.
  let scrollRange: Double
  let metrics: DockMetrics
  let restFrame: CGRect
  let expandedFrame: CGRect

  init(settings: DockSettings, tiles: [DockTile], screen: CGRect) {
    let along = settings.edge == .bottom ? screen.width : screen.height
    let wanted = settings.metrics()
    let available = along - 2 * max(settings.distance, 8)
    let tiles = settings.overflow.shown(tiles, metrics: wanted, available: available)
    self.tiles = tiles
    let shapes = tiles.map(\.shape)
    let unbounded = settings.overflow == .unbounded
    let keepsSize = unbounded || settings.overflow == .scroll
    let icon =
      keepsSize ? wanted.icon : Magnification.fittingIcon(shapes: shapes, metrics: wanted, available: available)
    let metrics = settings.metrics(icon: icon)
    self.metrics = metrics
    let tilesLength = Magnification.restLength(shapes: shapes, metrics: metrics)
    // A full-width glass is never shorter than tiles that run past the edge.
    let barLength = settings.look.fullWidth ? max(available, unbounded ? tilesLength : 0, 0) : nil
    self.barLength = barLength
    let scrolls = settings.overflow == .scroll && tilesLength > available
    scrollRange = scrolls ? tilesLength - max(available, 0) : 0
    let length = barLength ?? (scrolls ? max(available, 0) : tilesLength)
    let extra = Magnification.maximumExtra(shapes: shapes, metrics: metrics)
    // The window that grows for the magnification keeps the bar's centre: the view
    // lays the bar out in its middle.
    let center = Self.center(
      edge: settings.edge, screen: screen, length: length, margin: max(settings.distance, 8),
      position: barLength == nil ? settings.position : 0.5)
    let rest = Self.frame(
      edge: settings.edge, screen: screen, distance: settings.distance, length: length, thickness: metrics.thickness,
      center: center)
    restFrame = rest
    let grown = Self.frame(
      edge: settings.edge, screen: screen, distance: settings.distance,
      length: unbounded ? length + extra + 8 : min(length + extra + 8, along),
      thickness: Self.expandedThickness(metrics: metrics, edge: settings.edge), center: center)
    expandedFrame = grown
  }

  /// The bar's centre along the edge at `position` (0 start, 1 end), keeping `margin`
  /// from the screen's ends; on a side edge the start is the top. A bar longer than
  /// the room runs past the far end at the start, past both ends in the middle.
  static func center(edge: DockEdge, screen: CGRect, length: Double, margin: Double, position: Double) -> Double {
    let along = edge == .bottom ? screen.width : screen.height
    let free = along - 2 * margin - length
    let offset = margin + free * position.clamped(to: 0...1) + length / 2
    return edge == .bottom ? screen.minX + offset : screen.maxY - offset
  }

  /// Room across the edge for magnified tiles, their bounce and the title.
  static func expandedThickness(metrics: DockMetrics, edge: DockEdge) -> Double {
    let tallest = metrics.icon * max(metrics.amount, 1)
    let title = edge == .bottom ? 8 + 24.0 : 8 + 260.0
    return metrics.padding + max(tallest + title, tallest * 1.57 + 4)
  }

  /// A rectangle along the edge, `distance` away from it, centred on `center` (the
  /// screen's middle by default).
  static func frame(
    edge: DockEdge, screen: CGRect, distance: Double, length: Double, thickness: Double, center: Double? = nil
  ) -> CGRect {
    switch edge {
    case .bottom:
      let middle = center ?? screen.midX
      return CGRect(x: middle - length / 2, y: screen.minY + distance, width: length, height: thickness).integral
    case .left:
      let middle = center ?? screen.midY
      return CGRect(x: screen.minX + distance, y: middle - length / 2, width: thickness, height: length).integral
    case .right:
      let middle = center ?? screen.midY
      return CGRect(
        x: screen.maxX - distance - thickness, y: middle - length / 2, width: thickness, height: length
      ).integral
    }
  }
}
