// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// What the bar does when its tiles, at the icon size chosen, are longer than the
/// screen's edge (DockFix's "overflow"): the icons get smaller until it fits, as in
/// Apple's Dock, or they keep their size and what does not fit is left out, from the
/// end (the Trash always stays, last, with the divider before it), or they keep their
/// size and the bar runs past the screen's edge (DockFix's "unbounded"), or they keep
/// their size and scroll inside a bar as long as the room (DockFix's "scroll").
enum DockOverflow: String, Codable, CaseIterable, Sendable {
  case scaleToFit
  case clip
  case unbounded
  case scroll

  /// The tiles the bar shows within `available` points at `metrics`. Leaving out goes
  /// one tile at a time from the end (dividers follow their group), and stops when
  /// only dividers and the Trash are left: the icons get smaller from there.
  func shown(_ tiles: [DockTile], metrics: DockMetrics, available: Double) -> [DockTile] {
    guard self == .clip else { return tiles }
    var kept = tiles
    while Magnification.restLength(shapes: kept.map(\.shape), metrics: metrics) > available,
      let last = kept.lastIndex(where: { !$0.isDivider && $0.kind != .trash })
    {
      kept.remove(at: last)
      kept = DockItems.collapsingDividers(kept)
    }
    return kept
  }
}
