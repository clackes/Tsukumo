// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import ModuleKit
import Testing

@testable import DesignSystem

@Suite("Widget board")
@MainActor
struct WidgetBoardTests {
  private func placement(_ id: String) -> WidgetPlacement {
    WidgetPlacement(widgetID: id, column: 0, row: 0, size: .wide)
  }

  @Test("a new page goes last, drops empty pages, is shown and saved")
  func appendPage() {
    let model = WidgetBoardModel(grid: WidgetGrid(columns: 2, rows: 5, pages: [[placement("a")], []]))
    var saved: WidgetGrid?
    model.onChange = { saved = $0 }
    model.appendPage([placement("b")])
    #expect(model.grid.pages.map { $0.map(\.widgetID) } == [["a"], ["b"]])
    #expect(model.page == 1)
    #expect(saved == model.grid)
  }

  @Test("nothing is added at the page limit or without widgets")
  func appendPageLimits() {
    let model = WidgetBoardModel(grid: WidgetGrid(columns: 2, rows: 5, pages: [[placement("a")]]))
    model.maxPages = 1
    model.appendPage([placement("b")])
    #expect(model.grid.pages.count == 1)
    model.maxPages = .max
    model.appendPage([])
    #expect(model.grid.pages.count == 1)
  }

  @Test("\"+\" adds one empty page, shown in edit mode; Done drops it if it stays empty")
  func addPage() {
    let model = WidgetBoardModel(grid: WidgetGrid(columns: 2, rows: 5, pages: [[placement("a")]]))
    var saved: WidgetGrid?
    model.onChange = { saved = $0 }
    model.addPage()
    #expect(model.grid.pages.count == 2)
    #expect(model.isEditing)
    #expect(model.page == 1)
    #expect(saved == model.grid)
    // A second press while the new page is still empty goes nowhere new.
    model.addPage()
    #expect(model.grid.pages.count == 2)
    model.isEditing = false
    #expect(model.grid.pages.map { $0.map(\.widgetID) } == [["a"]])
    #expect(model.page == 0)
    #expect(saved == model.grid)
  }

  @Test("a widget from the library lands on the page in view; Done keeps a filled page")
  func addOnCurrentPage() {
    let model = WidgetBoardModel(grid: WidgetGrid(columns: 2, rows: 5, pages: [[placement("a")]]))
    model.addPage()
    model.add(WidgetDescriptor(id: "b", nameKey: "B", symbol: "b.circle", sizes: [.small], moduleID: "m"))
    #expect(model.grid.pages.map { $0.map(\.widgetID) } == [["a"], ["b"]])
    #expect(model.page == 1)
    model.isEditing = false
    #expect(model.grid.pages.count == 2)
  }

  @Test("pages are renamed, moved and removed, each a step of Undo; the page in view stays in view")
  func arrangingPages() {
    let model = WidgetBoardModel(grid: WidgetGrid(columns: 2, rows: 5, pages: ["a", "b", "c"].map { [placement($0)] }))
    let ids = { model.grid.pages.map { $0.map(\.widgetID).joined() } }
    var saved: WidgetGrid?
    model.onChange = { saved = $0 }
    model.pageTitle = { $0 == 1 ? "Overview" : nil }
    model.beginRenaming(0)
    #expect(model.isEditing && model.renamedPage == 0)
    model.rename(0, to: "Work")
    #expect(model.renamedPage == nil && saved?.names == ["Work", "", ""])
    #expect(model.name(ofPage: 0) == "Work" && model.name(ofPage: 1) == "Overview" && model.name(ofPage: 2) == nil)
    model.movePage(0, by: 1)
    #expect(ids() == ["b", "a", "c"] && model.page == 1 && model.name(ofPage: 1) == "Work")
    model.movePage(2, by: -1)
    #expect(ids() == ["b", "c", "a"] && model.page == 2)
    #expect(!model.canMovePage(2, by: 1) && !model.canMovePage(0, by: -1))
    model.removePage(0)
    #expect(ids() == ["c", "a"] && model.page == 1 && saved == model.grid)
    model.undo()
    #expect(ids() == ["b", "c", "a"] && model.grid.names == ["", "", "Work"])
    model.isEditing = false
    model.maxPages = 1
    model.beginRenaming(0)
    #expect(!model.isEditing && model.renamedPage == nil)
  }

  @Test("the library offers a widget once for each page")
  func onePerPage() {
    let model = WidgetBoardModel(grid: WidgetGrid(columns: 2, rows: 5, pages: [[placement("a")], [placement("b")]]))
    let widget = WidgetDescriptor(id: "a", nameKey: "A", symbol: "a.circle", sizes: [.wide], moduleID: "m")
    #expect(model.isOnCurrentPage("a"))
    model.page = 1
    #expect(!model.isOnCurrentPage("a"))
    model.add(widget)
    #expect(model.grid.pages.map { $0.map(\.widgetID) } == [["a"], ["b", "a"]] && model.isOnCurrentPage("a"))
  }

  @Test("no new page at the page limit")
  func addPageLimit() {
    let model = WidgetBoardModel(grid: WidgetGrid(columns: 2, rows: 5, pages: [[placement("a")]]))
    model.maxPages = 1
    #expect(!model.canAddPage)
    model.addPage()
    #expect(model.grid.pages.count == 1)
    #expect(!model.isEditing)
  }

  @Test("out of edit mode, rows held only by widgets of a module that is off close up")
  func compaction() {
    func at(_ id: String, _ column: Int, _ row: Int, _ size: WidgetSize = .small) -> WidgetPlacement {
      WidgetPlacement(widgetID: id, column: column, row: row, size: size)
    }
    // The default right island with Monitor off: Timer, four tiles, Clock, Network.
    let page = [
      at("islands.timer", 0, 0, .wide), at("monitor.cpu", 0, 1), at("monitor.memory", 1, 1),
      at("monitor.disk", 0, 2), at("monitor.battery", 1, 2), at("islands.clock", 0, 3, .wide),
      at("monitor.network", 0, 4, .wide),
    ]
    let rows = WidgetPageCompaction.rows(of: page) { !$0.hasPrefix("monitor.") }
    #expect(rows.count == 2)
    #expect(rows[page[0].id] == 0)
    #expect(rows[page[5].id] == 1)
    // Everything available: every widget where it was put, empty rows included.
    let spaced = [at("a", 0, 0, .wide), at("b", 0, 3, .wide)]
    #expect(WidgetPageCompaction.rows(of: spaced) { _ in true } == [spaced[0].id: 0, spaced[1].id: 3])
    // A row that still holds an available widget stays, even half empty.
    let half = [at("off", 0, 1), at("on", 1, 1), at("below", 0, 2, .wide)]
    #expect(WidgetPageCompaction.rows(of: half) { $0 != "off" } == [half[1].id: 1, half[2].id: 2])
    // Rows the user left empty stay; only the ones a missing widget held close.
    let mixed = [at("off", 0, 0, .wide), at("big", 0, 2, .large)]
    #expect(WidgetPageCompaction.rows(of: mixed) { $0 != "off" } == [mixed[1].id: 1])
  }

  @Test("out of edit mode a page of widgets whose modules are off is skipped, dots included")
  func hiddenPages() {
    let pages = [[placement("launcher")], [placement("off.media"), placement("off.shelf")], [placement("clipboard")]]
    let model = WidgetBoardModel(grid: WidgetGrid(columns: 2, rows: 5, pages: pages))
    #expect(model.shownPages == [0, 1, 2])
    model.isAvailable = { !$0.hasPrefix("off.") }
    #expect(model.shownPages == [0, 2])
    model.page = 1
    #expect(model.currentPage == 2)
    model.isEditing = true
    #expect(model.shownPages == [0, 1, 2])
    #expect(model.currentPage == 1)
    // An empty page stays (it invites to add widgets); with nothing to show, the first.
    let isOn = { (id: String) in !id.hasPrefix("off.") }
    #expect(WidgetPageCompaction.shownPages([[], [placement("off.a")]], isAvailable: isOn) == [0])
    #expect(WidgetPageCompaction.shownPages([[placement("off.a")], [placement("off.b")]], isAvailable: isOn) == [0])
  }
}
