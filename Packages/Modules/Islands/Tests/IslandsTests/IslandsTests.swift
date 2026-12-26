// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import DesignSystem
import ModuleKit
import Testing

@testable import Islands

@Suite("Islands")
@MainActor
struct IslandsTests {
  @Test("the right island starts with system widgets on one page; the left one with the launcher")
  func defaults() {
    let right = IslandsLayout.defaultGrid(for: .right)
    #expect(right.pages.count == 1)
    #expect(right.pages[0].map(\.widgetID).contains("monitor.cpu"))
    let left = IslandsLayout.defaultGrid(for: .left)
    #expect(left.pages.count == 1)
    #expect(left.pages[0].map(\.widgetID) == [IslandsLayout.launcherID])
    #expect(left.pages[0].first?.size == WidgetSize(columns: 2, rows: 5))
  }

  @Test("the Overview page fills the island without overlaps")
  func overview() {
    let page = IslandsLayout.overviewPage()
    let grid = WidgetGrid(columns: IslandsLayout.columns, rows: IslandsLayout.rows, pages: [page])
    for placement in page {
      #expect(
        grid.canPlace(placement.size, column: placement.column, row: placement.row, page: 0, ignoring: placement.id))
    }
    #expect(page.reduce(0) { $0 + $1.size.columns * $1.size.rows } == IslandsLayout.columns * IslandsLayout.rows)
    #expect(page.map(\.widgetID) == ["monitor.devices", "island.calendar", "islands.activity", "island.media"])
    #expect(IslandsLayout.overviewPageIndex(in: IslandsLayout.defaultGrid(for: .right)) == nil)
    let shuffled = WidgetGrid(columns: 2, rows: 5, pages: [[], Array(page.reversed())])
    #expect(IslandsLayout.overviewPageIndex(in: shuffled) == 1)
  }

  @Test("an Overview added with a stand-in for Up Next (22-23 Dec 2026) is still found")
  func overviewFormerStandIns() {
    for standIn in ["islands.today", "islands.week"] {
      let page = IslandsLayout.overviewPage().map { placement in
        placement.widgetID == "island.calendar"
          ? WidgetPlacement(widgetID: standIn, column: placement.column, row: placement.row, size: placement.size)
          : placement
      }
      let grid = WidgetGrid(columns: 2, rows: 5, pages: [[], page])
      #expect(IslandsLayout.overviewPageIndex(in: grid) == 1)
    }
  }

  @Test("a grid saved with other dimensions is replaced by the default")
  func validation() {
    let old = WidgetGrid(columns: 3, rows: 3)
    let ids = { (grid: WidgetGrid) in grid.pages.flatMap { $0.map(\.widgetID) } }
    #expect(ids(IslandsLayout.validated(old, side: .right)) == ids(IslandsLayout.defaultGrid(for: .right)))
  }

  @Test("cycling the size skips sizes that do not fit and saves the change")
  func cycleSize() throws {
    var grid = WidgetGrid(columns: 2, rows: 5)
    let added = grid.add("a", size: .small)
    let left = try #require(added)
    grid.add("b", size: .small)
    let model = EdgeIslandModel(side: .right, grid: grid)
    var saved: WidgetGrid?
    model.board.onChange = { saved = $0 }
    // .wide does not fit next to "b"; the next allowed size, 1×2, does.
    model.board.cycleSize(left, allowed: [.small, .wide, WidgetSize(columns: 1, rows: 2)])
    #expect(saved?.pages[0].first { $0.id == left.id }?.size == WidgetSize(columns: 1, rows: 2))
  }

  @Test("adding from the library opens edit mode on the widget's page")
  func addFromLibrary() {
    let model = EdgeIslandModel(side: .left, grid: WidgetGrid(columns: 2, rows: 5))
    model.board.showsLibrary = true
    model.board.add(WidgetDescriptor(id: "x", nameKey: "X", symbol: "star", sizes: [.large], moduleID: "m"))
    #expect(model.board.isPlaced("x"))
    #expect(model.board.isEditing && !model.board.showsLibrary && model.board.page == 0)
  }

  @Test("a dragged widget snaps to the nearest cell, or goes to the next or previous page")
  func dropTarget() {
    let step = WidgetBoardModel.step
    func target(_ placement: WidgetPlacement, _ width: CGFloat, _ height: CGFloat) -> WidgetBoardModel.DropTarget {
      WidgetBoardModel.dropTarget(
        for: placement, translation: CGSize(width: width, height: height), columns: 2, rows: 5)
    }
    let small = WidgetPlacement(widgetID: "a", column: 0, row: 0, size: .small)
    #expect(target(small, step * 0.6, step * 1.4) == .init(column: 1, row: 1, pageOffset: 0))
    #expect(target(small, step * 2.2, 0) == .init(column: 0, row: 0, pageOffset: 1))
    #expect(target(small, -step, 0) == .init(column: 1, row: 0, pageOffset: -1))
    let wide = WidgetPlacement(widgetID: "w", column: 0, row: 4, size: .wide)
    #expect(target(wide, step * 0.8, step * 3) == .init(column: 0, row: 4, pageOffset: 0))
  }

  @Test("dropping on a same-size widget swaps them and saves")
  func dropSwaps() throws {
    var grid = WidgetGrid(columns: 2, rows: 5)
    let firstAdded = grid.add("first", size: .small)
    grid.add("second", size: .small)
    let first = try #require(firstAdded)
    let model = EdgeIslandModel(side: .right, grid: grid)
    var saved: WidgetGrid?
    model.board.onChange = { saved = $0 }
    model.board.drop(first, column: 1, row: 0, pageOffset: 0)
    #expect(saved?.placement(atColumn: 1, row: 0, page: 0)?.widgetID == "first")
    #expect(saved?.placement(atColumn: 0, row: 0, page: 0)?.widgetID == "second")
  }
}

@Suite("Widget editor undo")
@MainActor
struct WidgetUndoTests {
  @Test("⌘Z undoes adding, removing and moving, one step at a time")
  func undo() throws {
    let board = WidgetBoardModel(grid: WidgetGrid(columns: 2, rows: 5))
    board.add(WidgetDescriptor(id: "a", nameKey: "A", symbol: "star", sizes: [.small], moduleID: "m"))
    board.add(WidgetDescriptor(id: "b", nameKey: "B", symbol: "star", sizes: [.small], moduleID: "m"))
    let added = board.grid.pages[0].first { $0.widgetID == "a" }
    let first = try #require(added)
    board.drop(first, column: 0, row: 2, pageOffset: 0)
    board.remove(try #require(board.grid.pages[0].first { $0.widgetID == "b" }))
    #expect(board.canUndo)
    board.undo()
    #expect(board.isPlaced("b"))
    board.undo()
    #expect(board.grid.pages[0].first { $0.widgetID == "a" }?.row == 0)
    board.undo()
    board.undo()
    #expect(board.grid.pages == [[]] && !board.canUndo)
  }

  @Test("undo history ends with Done; changes that do nothing are not recorded")
  func session() {
    var saved = 0
    let board = WidgetBoardModel(grid: WidgetGrid(columns: 2, rows: 5))
    board.onChange = { _ in saved += 1 }
    board.add(WidgetDescriptor(id: "a", nameKey: "A", symbol: "star", sizes: [.small], moduleID: "m"))
    board.isEditing = false
    #expect(!board.canUndo && saved == 1)
    let placement = board.grid.pages[0][0]
    board.cycleSize(placement, allowed: [.small])
    #expect(!board.canUndo && saved == 1)
  }
}
