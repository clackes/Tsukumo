// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import ModuleKit

/// Screen edge an island sits on.
public enum EdgeSide: String, Codable, CaseIterable, Sendable {
  case left, right
}

/// Grid of an edge island and its first-launch content (DESIGN.md §2.1.2).
enum IslandsLayout {
  static let columns = 2
  static let rows = 5

  static func key(_ side: EdgeSide) -> String { "layout.\(side.rawValue)" }

  static let launcherID = "islands.launcher"
  /// A whole page, or a little less to keep a row of widgets under it.
  static let launcherSizes = [
    WidgetSize(columns: columns, rows: rows), WidgetSize(columns: columns, rows: 4),
    WidgetSize(columns: columns, rows: 3),
  ]

  /// Right: system at a glance, a timer and the clock. Left: the launcher, as Swivora's.
  static func defaultGrid(for side: EdgeSide) -> WidgetGrid {
    var grid = WidgetGrid(columns: columns, rows: rows)
    guard side == .right else { return addingLauncher(to: grid) }
    for (id, size) in [
      ("islands.timer", WidgetSize.wide),
      ("monitor.cpu", .small), ("monitor.memory", .small),
      ("monitor.disk", .small), ("monitor.battery", .small),
      ("islands.clock", .wide),
      ("monitor.network", .wide),
    ] {
      grid.add(id, size: size)
    }
    return grid
  }

  /// The grid with the launcher as its first page, unless it already has one; empty
  /// pages are dropped.
  static func addingLauncher(to grid: WidgetGrid) -> WidgetGrid {
    guard !grid.pages.joined().contains(where: { $0.widgetID == launcherID }) else { return grid }
    let page = [WidgetPlacement(widgetID: launcherID, column: 0, row: 0, size: launcherSizes[0])]
    var changed = grid
    changed.dropEmptyPages()
    changed.insertPage(page, at: 0)
    return changed
  }

  /// Widgets that stood in for the Island module's on Overview pages added with that
  /// module off, from 22 to 23 Dec 2026; this module now offers its ids itself.
  static let formerStandIns = ["islands.today": "island.calendar", "islands.week": "island.calendar"]

  /// Swivora's Overview page (DESIGN.md §2.1.8): batteries, the day and what comes,
  /// the activity grid, what plays. Up Next and Now Playing work with the Island module
  /// off too: this module registers their ids as fallbacks.
  static func overviewPage() -> [WidgetPlacement] {
    [
      WidgetPlacement(widgetID: "monitor.devices", column: 0, row: 0, size: .wide),
      WidgetPlacement(widgetID: "island.calendar", column: 0, row: 1, size: .wide),
      WidgetPlacement(widgetID: "islands.activity", column: 0, row: 2, size: .large),
      WidgetPlacement(widgetID: "island.media", column: 0, row: 4, size: .wide),
    ]
  }

  /// The page holding exactly the Overview's widgets, or a former stand-in, wherever
  /// the user moved them.
  static func overviewPageIndex(in grid: WidgetGrid) -> Int? {
    let wanted = overviewPage().map(\.widgetID).sorted()
    let originals = formerStandIns
    return grid.pages.firstIndex { page in
      page.map { originals[$0.widgetID] ?? $0.widgetID }.sorted() == wanted
    }
  }

  /// A saved grid with other dimensions (older version) is replaced by the default.
  static func validated(_ grid: WidgetGrid?, side: EdgeSide) -> WidgetGrid {
    guard let grid, grid.columns == columns, grid.rows == rows else { return defaultGrid(for: side) }
    return grid
  }
}
