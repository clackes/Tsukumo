// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import DesignSystem
import Foundation
import ModuleKit
import SwiftUI
import Testing

@testable import Islands

@Suite("Strip beside the notch")
@MainActor
struct TopStripTests {
  @Test("it starts as Swivora's strip without the network: the date tile, the week, four clocks")
  func defaults() {
    let grid = TopStripLayout.defaultGrid()
    #expect(grid.pages.count == 1)
    #expect(grid.pages[0].map(\.widgetID) == ["islands.today", "islands.week", "islands.worldclocks"])
    #expect(grid.pages[0].map(\.size) == [.small, .wide, TopStripLayout.clocksRow])
    #expect(grid.pages[0].map(\.column) == [0, 1, 3])
  }

  @Test("a saved strip with other dimensions or more pages is replaced by the default")
  func validation() {
    let ids = { (grid: WidgetGrid) in grid.pages.flatMap { $0.map(\.widgetID) } }
    let defaults = ids(TopStripLayout.defaultGrid())
    #expect(ids(TopStripLayout.validated(WidgetGrid(columns: 6, rows: 1))) == defaults)
    #expect(ids(TopStripLayout.validated(WidgetGrid(columns: 8, rows: 1, pages: [[], []]))) == defaults)
    var mine = WidgetGrid(columns: 8, rows: 1)
    mine.add("islands.timer", size: .wide)
    #expect(ids(TopStripLayout.validated(mine)) == ["islands.timer"])
  }

  @Test("the strip hangs under the menu bar with its right end beside the notch")
  func geometry() {
    let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)
    let size = CGSize(width: 544, height: 96)
    let notched = TopStripGeometry.frame(size: size, screen: screen, menuBarHeight: 37.5, notch: 751...959)
    #expect(notched.maxX == 751 - TopStripGeometry.notchGap)
    #expect(notched.maxY == CGFloat(1112 - 38))
    #expect(notched.size == size)
    // No notch: where the left side of one would be.
    let plain = TopStripGeometry.frame(size: size, screen: screen, menuBarHeight: 24, notch: nil)
    #expect(plain.maxX == 855 - TopStripGeometry.missingNotchHalfWidth - TopStripGeometry.notchGap)
    #expect(plain.maxY == CGFloat(1112 - 24))
    // Wider than the room left of the notch: it starts at the screen's left side.
    let wide = TopStripGeometry.frame(
      size: CGSize(width: 900, height: 96), screen: screen, menuBarHeight: 37.5, notch: 751...959)
    #expect(wide.minX == 0)
  }

  @Test("widgets sit side by side; an empty strip keeps a cell for the + button")
  func contentWidth() {
    #expect(TopStripModel.contentWidth([]) == WidgetMetrics.cell)
    let placements = TopStripLayout.defaultGrid().pages[0]
    let expected =
      WidgetMetrics.frame(.small).width + WidgetMetrics.frame(.wide).width
      + WidgetMetrics.frame(TopStripLayout.clocksRow).width
    #expect(TopStripModel.contentWidth(placements) == expected + WidgetMetrics.gap * 2)
    #expect(TopStripModel.gridWidth <= 751 - TopStripGeometry.notchGap - TopStripModel.padding * 2)
  }

  @Test("the finished timer's card widens the strip by a 2×1 cell while it shows")
  func timerCard() {
    let catalog = WidgetCatalog()
    let model = TopStripModel(grid: TopStripLayout.defaultGrid())
    // No module has registered the widgets: only the + cell is left.
    let plain = model.panelSize(in: catalog)
    model.finishedTimer = 300
    let withCard = model.panelSize(in: catalog)
    #expect(withCard.width == plain.width + WidgetMetrics.frame(.wide).width + WidgetMetrics.gap)
    #expect(withCard.height == plain.height)
    model.finishedTimer = nil
    #expect(model.panelSize(in: catalog) == plain)
  }

  @Test("the month opens under the row: side by side when the row is wide enough, else narrow and taller")
  func monthUnderTheRow() {
    let wide = TopStripModel.detailSize(rowWidth: 580)
    #expect(wide.width == 580)
    let narrow = TopStripModel.detailSize(rowWidth: 76)
    #expect(narrow.width < TopStripModel.wideDetailWidth)
    #expect(narrow.height > wide.height)
    let model = TopStripModel(grid: TopStripLayout.defaultGrid())
    let catalog = WidgetCatalog()
    let closed = model.panelSize(in: catalog)
    model.detail = AnyView(EmptyView())
    let open = model.panelSize(in: catalog)
    #expect(open.height > closed.height)
    #expect(open.width >= narrow.width)
  }

  @Test("World Clocks shows one, two or four clocks by size, four across in the strip")
  func clockCount() {
    #expect(WorldClocks.count(for: .small) == 2)
    #expect(WorldClocks.count(for: .wide) == 2)
    #expect(WorldClocks.count(for: .large) == 4)
    #expect(WorldClocks.count(for: TopStripLayout.clocksRow) == 4)
  }

  @Test("saves from before the strip turn it on; a saved choice stays")
  func preferences() throws {
    let old = try JSONDecoder().decode(EdgePreferences.self, from: Data(#"{"right":true,"left":true}"#.utf8))
    #expect(old.strip)
    let off = try JSONDecoder().decode(EdgePreferences.self, from: Data(#"{"strip":false}"#.utf8))
    #expect(!off.strip)
  }
}
