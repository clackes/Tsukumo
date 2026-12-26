// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import SwiftUI
import Testing

@testable import ModuleKit

@Suite("Widget grid and catalog")
struct WidgetGridTests {
  @Test("a saved layout without pages, or with zero columns, comes back usable")
  func decodesSafely() throws {
    let empty = Data(#"{"columns":4,"rows":2,"pages":[]}"#.utf8)
    let grid = try JSONDecoder().decode(WidgetGrid.self, from: empty)
    #expect(grid.pages.count == 1)
    #expect(grid.pages[0].isEmpty)
    let flat = Data(#"{"columns":0,"rows":-3,"pages":[[]]}"#.utf8)
    let fixed = try JSONDecoder().decode(WidgetGrid.self, from: flat)
    #expect(fixed.columns == 1)
    #expect(fixed.rows == 1)
    var full = WidgetGrid(columns: 4, rows: 2)
    full.add("islands.clock", size: WidgetSize(columns: 2, rows: 1))
    let back = try JSONDecoder().decode(WidgetGrid.self, from: JSONEncoder().encode(full))
    #expect(back == full)
  }

  @Test("pages have names that follow them; an older save has none; a named page stays when empty")
  func namedPages() throws {
    let old = Data(#"{"columns":2,"rows":2,"pages":[[],[]]}"#.utf8)
    var grid = try JSONDecoder().decode(WidgetGrid.self, from: old)
    #expect(grid.names == ["", ""])
    grid.renamePage(0, to: "  Work \n")
    grid.renamePage(1, to: String(repeating: "a", count: 80))
    grid.renamePage(5, to: "nowhere")
    #expect(grid.names[0] == "Work" && grid.names[1].count == WidgetGrid.nameLimit)
    grid.renamePage(1, to: "")
    grid.dropEmptyPages()
    #expect(grid.names == ["Work"])
    let added = grid.add("a", size: .large)
    let widget = try #require(added)
    grid.insertPage([], at: 0)
    grid.movePage(1, to: 0)
    #expect(grid.names == ["Work", ""] && grid.pages[0] == [widget])
    // Its last widget gone, the named page is still there; so is it after a move.
    let moved = grid.move(widget.id, toColumn: 0, row: 0, page: 1)
    #expect(moved && grid.names == ["Work", ""] && grid.pages[0].isEmpty)
    let back = try JSONDecoder().decode(WidgetGrid.self, from: JSONEncoder().encode(grid))
    #expect(back == grid)
    grid.removePage(0)
    #expect(grid.names == [""] && grid.pages == [[grid.pages[0][0]]])
    grid.removePage(0)
    #expect(grid.names == [""] && grid.pages == [[]])
    // A lone empty page gives its place.
    grid.insertPage([widget], at: 1)
    #expect(grid.pages == [[widget]] && grid.names == [""])
  }

  @Test("widgets fill the first page row by row, then a new page")
  func addFillsPages() throws {
    var grid = WidgetGrid(columns: 2, rows: 2)
    let firstResult = grid.add("a", size: .wide)
    let first = try #require(firstResult)
    let secondResult = grid.add("b", size: .small)
    let second = try #require(secondResult)
    let thirdResult = grid.add("c", size: .large)
    let third = try #require(thirdResult)
    #expect((first.column, first.row) == (0, 0))
    #expect((second.column, second.row) == (0, 1))
    #expect(grid.pages.count == 2)
    #expect(grid.pages[1] == [third])
  }

  @Test("a widget larger than the grid is refused")
  func tooLarge() {
    var grid = WidgetGrid(columns: 2, rows: 4)
    let added = grid.add("x", size: .extraWide)
    #expect(added == nil)
    #expect(grid.pages == [[]])
  }

  @Test("overlaps and out-of-grid positions are refused")
  func placementRules() throws {
    var grid = WidgetGrid(columns: 2, rows: 4)
    let bigResult = grid.add("a", size: .large)
    let big = try #require(bigResult)
    #expect(!grid.canPlace(.small, column: 1, row: 1, page: 0))
    #expect(grid.canPlace(.small, column: 1, row: 1, page: 0, ignoring: big.id))
    #expect(!grid.canPlace(.wide, column: 1, row: 2, page: 0))
    #expect(grid.canPlace(.wide, column: 0, row: 2, page: 0))
  }

  @Test("moving to a new page creates it; emptied pages disappear")
  func moveAcrossPages() throws {
    var grid = WidgetGrid(columns: 2, rows: 2)
    let itemResult = grid.add("a", size: .small)
    let item = try #require(itemResult)
    let moved = grid.move(item.id, toColumn: 1, row: 1, page: 1)
    #expect(moved)
    #expect(grid.pages.count == 1)
    #expect(grid.pages[0].first?.column == 1)
    let outside = grid.move(item.id, toColumn: 2, row: 0, page: 0)
    #expect(!outside)
    #expect(grid.pages.count == 1)
  }

  @Test("a widget goes on the page asked for when it has room, otherwise on the first with room")
  func addPreferring() {
    var grid = WidgetGrid(columns: 2, rows: 1)
    grid.add("a", size: .small)
    grid.appendEmptyPage()
    grid.add("b", size: .small, preferring: 1)
    #expect(grid.pages.map { $0.map(\.widgetID) } == [["a"], ["b"]])
    grid.add("c", size: .wide, preferring: 1)
    #expect(grid.pages.map { $0.map(\.widgetID) } == [["a"], ["b"], ["c"]])
    grid.add("d", size: .small, preferring: 9)
    #expect(grid.pages[0].map(\.widgetID) == ["a", "d"])
  }

  @Test("an empty page the user added stays through moves on other pages; dropEmptyPages clears it")
  func emptyPageStays() throws {
    var grid = WidgetGrid(columns: 2, rows: 2)
    let itemResult = grid.add("a", size: .small)
    let item = try #require(itemResult)
    grid.appendEmptyPage()
    grid.appendEmptyPage()
    #expect(grid.pages.count == 2)
    let moved = grid.move(item.id, toColumn: 1, row: 0, page: 0)
    #expect(moved)
    let outside = grid.move(item.id, toColumn: 2, row: 0, page: 2)
    #expect(!outside)
    #expect(grid.pages.count == 2)
    grid.dropEmptyPages()
    #expect(grid.pages.count == 1)
  }

  @Test("resize only where it fits; remove keeps one page")
  func resizeAndRemove() throws {
    var grid = WidgetGrid(columns: 2, rows: 2)
    let leftResult = grid.add("a", size: .small)
    let left = try #require(leftResult)
    _ = grid.add("b", size: .small)
    let widened = grid.resize(left.id, to: .wide)
    #expect(!widened)
    let tall = grid.resize(left.id, to: WidgetSize(columns: 1, rows: 2))
    #expect(tall)
    grid.remove(left.id)
    for placement in grid.pages[0] { grid.remove(placement.id) }
    #expect(grid.pages == [[]])
  }

  @Test("dropping on a widget of the same size swaps them; on a different size nothing moves")
  func swap() throws {
    var grid = WidgetGrid(columns: 2, rows: 2)
    let addedA = grid.add("a", size: .small)
    let addedB = grid.add("b", size: .small)
    let addedC = grid.add("c", size: .wide)
    let first = try #require(addedA)
    let second = try #require(addedB)
    let wide = try #require(addedC)
    let swapped = grid.moveOrSwap(first.id, toColumn: 1, row: 0, page: 0)
    #expect(swapped)
    #expect(grid.placement(atColumn: 0, row: 0, page: 0)?.id == second.id)
    #expect(grid.placement(atColumn: 1, row: 0, page: 0)?.id == first.id)
    let refused = grid.moveOrSwap(first.id, toColumn: 0, row: 1, page: 0)
    #expect(!refused)
    #expect(grid.placement(atColumn: 1, row: 1, page: 0)?.id == wide.id)
  }

  @Test("layouts survive JSON")
  func codable() throws {
    var grid = WidgetGrid(columns: 2, rows: 4)
    grid.add("monitor.cpu", size: .large)
    let data = try JSONEncoder().encode(grid)
    #expect(try JSONDecoder().decode(WidgetGrid.self, from: data) == grid)
  }

  @Test("the catalog forgets a module's widgets when its bag closes")
  @MainActor
  func catalogFollowsModule() {
    let catalog = WidgetCatalog()
    let bag = ResourceBag()
    let descriptor = WidgetDescriptor(
      id: "test.clock", nameKey: "Clock", symbol: "clock", sizes: [.small], moduleID: "test")
    catalog.register(descriptor, in: bag) { _ in Text(verbatim: "12:00") }
    #expect(catalog.descriptors == [descriptor])
    #expect(catalog.view(for: "test.clock", size: .small) != nil)
    #expect(catalog.view(for: "test.clock", size: .large) == nil)
    bag.close()
    #expect(catalog.descriptors.isEmpty)
  }

  @Test("two modules may offer the same widget: the latest is used, the earlier one comes back")
  @MainActor
  func catalogStacksRegistrations() {
    let catalog = WidgetCatalog()
    let island = ResourceBag()
    let islands = ResourceBag()
    let full = WidgetDescriptor(
      id: "island.media", nameKey: "Now Playing", symbol: "music.note", sizes: [.wide, .large], moduleID: "island")
    let fallback = WidgetDescriptor(
      id: "island.media", nameKey: "Now Playing", symbol: "music.note", sizes: [.wide], moduleID: "islands")
    catalog.register(full, in: island) { _ in Text(verbatim: "island") }
    catalog.register(fallback, in: islands) { _ in Text(verbatim: "islands") }
    #expect(catalog.descriptors == [fallback])
    #expect(catalog.view(for: "island.media", size: .large) == nil)
    islands.close()
    #expect(catalog.descriptor("island.media") == full)
    #expect(catalog.view(for: "island.media", size: .large) != nil)
    island.close()
    #expect(catalog.descriptors.isEmpty)
  }

  @Test("a fallback is used only while the module it stands in for is off, whichever started first")
  @MainActor
  func catalogFallback() {
    let catalog = WidgetCatalog()
    let island = ResourceBag()
    let islands = ResourceBag()
    let full = WidgetDescriptor(
      id: "island.calendar", nameKey: "Up Next", symbol: "calendar", sizes: [.wide], moduleID: "island")
    let fallback = WidgetDescriptor(
      id: "island.calendar", nameKey: "Up Next", symbol: "calendar", sizes: [.wide], moduleID: "islands")
    catalog.register(full, in: island) { _ in Text(verbatim: "island") }
    catalog.register(fallback, in: islands, fallback: true) { _ in Text(verbatim: "islands") }
    #expect(catalog.descriptor("island.calendar") == full)
    island.close()
    #expect(catalog.descriptor("island.calendar") == fallback)
    // The module comes back after the fallback: it wins again.
    let again = ResourceBag()
    catalog.register(full, in: again) { _ in Text(verbatim: "island") }
    #expect(catalog.descriptor("island.calendar") == full)
    again.close()
    islands.close()
    #expect(catalog.descriptors.isEmpty)
  }
}
