// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import MediaKit
import ModuleKit
import SwiftUI

/// The open island's widget pages: a 4×2 board under the notch band, with its
/// editor (DESIGN.md §2.1.2). Reached with two fingers to the left.
struct IslandWidgetsPage: View {
  let model: IslandModel
  let board: WidgetBoardModel
  let catalog: WidgetCatalog
  let look: SharedWidgetLook?

  static let columns = 4
  static let rows = 2
  static let spacing: CGFloat = 8
  static var gridSize: CGSize { WidgetMetrics.frame(WidgetSize(columns: columns, rows: rows)) }
  /// Height beyond the closed body: grid, footer and spacing under the notch band.
  static var extraHeight: CGFloat {
    gridSize.height + WidgetBoardFooter.height + spacing * 3 - IslandGeometry.expandedBodyHeight
  }

  var body: some View {
    VStack(spacing: Self.spacing) {
      Color.clear.frame(height: model.notch.rect.height)
      Group {
        if board.showsLibrary {
          WidgetLibraryList(model: board, catalog: catalog)
        } else {
          WidgetPageGrid(placements: board.grid.pages[board.currentPage], model: board, catalog: catalog)
            .id(board.currentPage)
            .transition(.blurReplace)
        }
      }
      .frame(width: Self.gridSize.width, height: Self.gridSize.height, alignment: .topLeading)
      WidgetBoardFooter(model: board)
        .frame(width: Self.gridSize.width)
    }
    .padding(.bottom, Self.spacing)
    .animation(.snappy(duration: 0.3), value: board.currentPage)
    .foregroundStyle(.white)
    .widgetLook(look?.look ?? WidgetLook())
  }
}

extension IslandModule {
  static let boardKey = "widgets"

  /// Default notch widgets: system at a glance, if Monitor is on.
  static func defaultBoard() -> WidgetGrid {
    var grid = WidgetGrid(columns: IslandWidgetsPage.columns, rows: IslandWidgetsPage.rows)
    for id in ["monitor.cpu", "monitor.memory", "monitor.disk", "monitor.battery"] {
      grid.add(id, size: .small)
    }
    grid.add("monitor.network", size: .wide)
    return grid
  }

  func startBoard(model: IslandModel) {
    let saved: WidgetGrid? = context.settings.value(forKey: Self.boardKey, moduleID: Self.descriptor.id)
    let valid = saved.flatMap {
      $0.columns == IslandWidgetsPage.columns && $0.rows == IslandWidgetsPage.rows ? $0 : nil
    }
    let board = WidgetBoardModel(grid: valid ?? Self.defaultBoard())
    let settings = context.settings
    let moduleID = Self.descriptor.id
    let key = Self.boardKey
    board.onChange = { grid in try? settings.set(grid, forKey: key, moduleID: moduleID) }
    board.openSettings = { [events = context.events] in events.requestSettings(of: moduleID) }
    model.catalog = context.widgets
    model.widgetLook = settings.shared(SharedWidgetLook.self)
    model.board = board
  }

  func setSwipeChangesTrack(_ value: Bool) {
    model?.swipeChangesTrack = value
    try? context.settings.set(value, forKey: "swipeChangesTrack", moduleID: Self.descriptor.id)
  }

  func setInvertsTrackSwipe(_ value: Bool) {
    model?.invertsTrackSwipe = value
    try? context.settings.set(value, forKey: "invertsTrackSwipe", moduleID: Self.descriptor.id)
  }

  /// A closed island opens again on the player, out of edit mode.
  func closePages() {
    guard let model, model.showsWidgets || model.board?.isBusy == true else { return }
    model.showsWidgets = false
    model.board?.isEditing = false
    model.board?.showsLibrary = false
  }

  /// Two-finger swipes. While the widgets are being edited they scroll the library
  /// or are ignored; over the Shelf left and right keep scrolling its files. On the
  /// closed island left and right change track, while there is one.
  func scrolled(_ event: NSEvent) {
    guard let model, let direction = swipe.feed(event), model.board?.isBusy != true else { return }
    let action = direction.action(
      isOpen: isOpen, changesTrack: model.swipeChangesTrack, invertsTrack: model.invertsTrackSwipe)
    switch action {
    case .track(let delta)?:
      guard model.media != nil else { return }
      MediaCenter.shared.send(delta > 0 ? .next : .previous)
      return
    case .open?, .close?:
      isOpen.toggle()
    case .page(let delta)?:
      let overShelf =
        !model.showsWidgets && model.showsShelf && event.locationInWindow.y < IslandGeometry.shelfHeight
      guard !overShelf, model.turnPage(delta) else { return }
    case nil:
      return
    }
    update()
  }
}
