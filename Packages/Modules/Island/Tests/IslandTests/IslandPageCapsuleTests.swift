// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import Testing

@testable import Island

/// NotchNook's workspace capsule in the open island.
@Suite("Island page capsule")
@MainActor
struct IslandPageCapsuleTests {
  private func model(pages: Int) -> IslandModel {
    let model = IslandModel()
    model.board = WidgetBoardModel(
      grid: WidgetGrid(columns: 4, rows: 2, pages: Array(repeating: [], count: pages)))
    return model
  }

  @Test("the player, then one icon per widget page")
  func count() {
    #expect(IslandModel().pageCount == 1)
    #expect(model(pages: 1).pageCount == 2)
    #expect(model(pages: 3).pageCount == 4)
  }

  @Test("choosing a page jumps straight to it, the player included")
  func choosing() {
    let model = model(pages: 3)
    #expect(model.currentPageIndex == 0)
    #expect(model.turnPage(3 - model.currentPageIndex))
    #expect(model.showsWidgets && model.currentPageIndex == 3)
    #expect(model.turnPage(1 - model.currentPageIndex))
    #expect(model.currentPageIndex == 1)
    #expect(model.turnPage(0 - model.currentPageIndex))
    #expect(!model.showsWidgets && model.currentPageIndex == 0)
    // The page already shown: nothing to do.
    #expect(!model.turnPage(0))
  }

  @Test("the player has a note, the widget pages a grid")
  func symbols() {
    #expect(IslandPageCapsule.symbol(0) == "music.note")
    #expect(IslandPageCapsule.symbol(2) == "square.grid.2x2.fill")
  }
}
