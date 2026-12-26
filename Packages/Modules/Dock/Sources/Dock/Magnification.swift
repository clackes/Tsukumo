// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Sizes the bar is laid out with, in points.
struct DockMetrics: Equatable, Sendable {
  var icon: Double
  var spacing: Double
  var padding: Double
  /// A divider's own width: with the spacing on both sides the gap is 24 pt, as in DockFix.
  var dividerWidth: Double
  /// Scale of the tile under the pointer (1 = no magnification).
  var amount: Double
  /// Reach on each side, in icons.
  var reach: Double

  var pitch: Double { icon + spacing }
  /// Half-width of the raised cosine. DockFix's reach "2.0 icons" measured as 2.3
  /// pitches on each side (134 pt with 52 pt icons and 6 pt spacing).
  var radius: Double { (reach + 0.3) * pitch }
  /// The bar's thickness across the edge.
  var thickness: Double { icon + 2 * padding }
}

/// Where each tile is along the bar. Offsets run along the edge from the bar's start;
/// `start` is where the bar begins relative to its resting start (negative while it
/// widens, by the same amount on both sides).
struct DockLayout: Equatable, Sendable {
  struct Slot: Equatable, Sendable {
    /// Start of the tile along the bar, from the bar's start.
    var offset: Double
    /// Length along the bar.
    var length: Double
    /// Size across the bar: the icon's side, or the divider's height.
    var size: Double

    var center: Double { offset + length / 2 }
  }

  var slots: [Slot]
  var start: Double
  var length: Double
}

/// What a tile is along the bar: an app or a widget `columns` icons wide (with the
/// spacing between them, so a wide widget takes the room of that many icons), or a
/// divider.
enum TileShape: Equatable, Hashable, Sendable {
  case tile(columns: Int)
  case divider
  /// Empty room `width` icons long; it magnifies like a tile.
  case spacer(width: Double)

  static let app = TileShape.tile(columns: 1)

  var isDivider: Bool { self == .divider }
}

/// The magnification of the dock (DESIGN.md §2.2.3): each tile's scale is a raised
/// cosine of its resting distance from the pointer. Distances are taken from the
/// resting centres, so the scales never feed back into themselves; the bar widens
/// evenly on both sides, as DockFix's does. A widget scales as a whole, from its
/// centre, keeping its width ratio, as DockFix's widgets do.
enum Magnification {
  /// Scale of a tile at `distance` from the pointer. `focus` eases the whole effect
  /// in and out (0 = resting, 1 = full).
  static func scale(distance: Double, metrics: DockMetrics, focus: Double) -> Double {
    let radius = metrics.radius
    guard radius > 0, abs(distance) < radius else { return 1 }
    let bump = 0.5 * (1 + cos(Double.pi * distance / radius))
    return 1 + (metrics.amount - 1) * focus * bump
  }

  /// A tile's resting length along the bar.
  static func restWidth(_ shape: TileShape, metrics: DockMetrics) -> Double {
    switch shape {
    case .divider: metrics.dividerWidth
    case .spacer(let width): max(width, 0) * metrics.icon
    case .tile(let columns):
      Double(max(columns, 1)) * metrics.icon + Double(max(columns, 1) - 1) * metrics.spacing
    }
  }

  /// Resting length of the bar, padding included.
  static func restLength(shapes: [TileShape], metrics: DockMetrics) -> Double {
    guard !shapes.isEmpty else { return 2 * metrics.padding }
    let widths = shapes.reduce(0) { $0 + restWidth($1, metrics: metrics) }
    return widths + metrics.spacing * Double(shapes.count - 1) + 2 * metrics.padding
  }

  /// Resting centres along the bar, from its start.
  static func restCenters(shapes: [TileShape], metrics: DockMetrics) -> [Double] {
    var position = metrics.padding
    return shapes.map { shape in
      let width = restWidth(shape, metrics: metrics)
      defer { position += width + metrics.spacing }
      return position + width / 2
    }
  }

  /// The layout for a pointer at `pointer` (resting coordinates along the bar, nil
  /// when it is away) and the given focus.
  static func layout(shapes: [TileShape], metrics: DockMetrics, pointer: Double?, focus: Double) -> DockLayout {
    let centers = restCenters(shapes: shapes, metrics: metrics)
    let scales = zip(shapes, centers).map { shape, center -> Double in
      guard !shape.isDivider, let pointer else { return 1 }
      return scale(distance: center - pointer, metrics: metrics, focus: focus)
    }
    var extra = 0.0
    var position = metrics.padding
    let slots = zip(shapes, scales).map { shape, scale -> DockLayout.Slot in
      let rest = restWidth(shape, metrics: metrics)
      let length = rest * scale
      extra += length - rest
      defer { position += length + metrics.spacing }
      return DockLayout.Slot(
        offset: position, length: length, size: shape.isDivider ? metrics.icon * 0.8 : metrics.icon * scale)
    }
    return DockLayout(slots: slots, start: -extra / 2, length: restLength(shapes: shapes, metrics: metrics) + extra)
  }

  /// The widest the bar gets, over every pointer position along it: the room the
  /// window needs while the pointer is inside.
  static func maximumExtra(shapes: [TileShape], metrics: DockMetrics) -> Double {
    let rest = restLength(shapes: shapes, metrics: metrics)
    let probes = stride(from: 0, through: rest, by: max(metrics.pitch / 4, 1))
    return probes.reduce(0) { widest, pointer in
      let length = layout(shapes: shapes, metrics: metrics, pointer: pointer, focus: 1).length
      return max(widest, length - rest)
    }
  }

  /// The largest icon, up to `metrics.icon`, whose resting bar fits in `available`.
  /// Widgets shrink with the icons.
  static func fittingIcon(shapes: [TileShape], metrics: DockMetrics, available: Double) -> Double {
    let icons = shapes.reduce(0.0) { total, shape in
      switch shape {
      case .tile(let columns): return total + Double(max(columns, 1))
      case .spacer(let width): return total + max(width, 0)
      case .divider: return total
      }
    }
    guard icons > 0, restLength(shapes: shapes, metrics: metrics) > available else { return metrics.icon }
    var zeroIcons = metrics
    zeroIcons.icon = 0
    let fixed = restLength(shapes: shapes, metrics: zeroIcons)
    return max(16, ((available - fixed) / icons).rounded(.down))
  }
}
