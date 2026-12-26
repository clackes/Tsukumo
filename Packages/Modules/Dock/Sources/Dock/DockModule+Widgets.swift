// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

// MARK: Widgets (phase 2)

extension DockModule {
  /// A widget in the saved dock, for Settings; `descriptor` is nil while its module is off.
  struct WidgetRow: Identifiable, Equatable {
    var id: String
    var columns: Int
    var descriptor: WidgetDescriptor?
  }

  var widgetRows: [WidgetRow] {
    items.compactMap { item in
      guard case .widget(let id, let columns) = item else { return nil }
      return WidgetRow(id: id, columns: columns, descriptor: context.widgets.descriptor(id))
    }
  }

  /// Widgets that can join the dock: one row high and not in it yet.
  var addableWidgets: [WidgetDescriptor] {
    let present = Set(items.compactMap(\.widgetID))
    return context.widgets.descriptors.filter { DockWidgets.canShow($0) && !present.contains($0.id) }
  }

  /// Adds a widget at its default width when that is one row high, else its smallest.
  func addWidget(_ descriptor: WidgetDescriptor) {
    let allowed = DockWidgets.columnsAllowed(descriptor.sizes)
    let preferred = descriptor.defaultSize.rows == 1 ? descriptor.defaultSize.columns : 0
    let columns = allowed.contains(preferred) ? preferred : allowed.first ?? 1
    changeItems(DockItems.addingWidget(descriptor.id, columns: columns, to: items))
  }

  func removeWidget(_ id: String) {
    changeItems(DockItems.removingWidget(id, from: items))
  }

  func setWidgetColumns(_ columns: Int, id: String) {
    changeItems(DockItems.resizingWidget(id, columns: columns, in: items))
  }

  func moveWidget(_ id: String, by step: Int) {
    changeItems(DockItems.movingWidget(id, by: step, in: items))
  }

  // MARK: Spacers

  func addSpacer(after tile: DockTile) {
    let index = tiles.firstIndex { $0.id == tile.id } ?? tiles.count
    changeItems(DockItems.addingSpacer(afterTileAt: index, tiles: tiles, items: items))
  }

  func removeSpacer(_ id: String) {
    changeItems(DockItems.removingSpacer(id, from: items))
  }

  func setSpacerWidth(_ width: Double, id: String) {
    changeItems(DockItems.resizingSpacer(id, width: width, in: items))
  }

  func moveSpacer(_ id: String, by step: Int) {
    changeItems(DockItems.movingSpacer(id, by: step, in: items))
  }

  /// What a widget with more to show gets for a click, as the settings say (DockFix's
  /// clock: "Show Calendar", "Open Calendar", "None"): the popover over its tile; no
  /// room, so the widget opens its app; or an action that does nothing.
  func widgetDetailAction(tileID: String) -> ((AnyView) -> Void)? {
    switch preferences.widgetClick {
    case .showDetail: { [weak self] detail in self?.toggleWidgetDetail(detail, tileID: tileID) }
    case .openApp: nil
    case .nothing: { _ in }
    }
  }

  /// The popover's key for a widget tile's detail; never a folder's path.
  static func detailKey(tileID: String) -> String { "detail:" + tileID }

  /// What a widget asks to show (the month, from a clock or a date) in a popover over
  /// its tile, as DockFix's clock shows its calendar; a second click closes it.
  func toggleWidgetDetail(_ detail: AnyView, tileID: String) {
    let key = Self.detailKey(tileID: tileID)
    if popover.key == key {
      popover.close()
      return
    }
    guard let rect = bar?.view.screenRect(forTileID: tileID) else { return }
    popover.show(
      DockWidgetDetail(content: AnyView(detail.environment(\.preferredMusicApp, preferences.musicApp))), key: key,
      tileRect: rect, edge: preferences.edge)
  }
}
