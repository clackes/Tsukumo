// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import Testing

@testable import Dock

/// Widgets inside the dock (DESIGN.md §2.2.3, phase 2).
@Suite("Dock widgets")
@MainActor
struct DockWidgetsTests {
  private let pinned = DockItems.defaults(pinned: ["com.apple.Music"])

  @Test("a new widget gets its own group before the Trash; the next one joins it; never twice")
  func adding() {
    let one = DockItems.addingWidget("islands.clock", columns: 2, to: pinned)
    #expect(
      one == [
        .app("com.apple.finder"), .app("com.apple.Music"), .divider, .runningApps, .divider,
        .widget(id: "islands.clock", columns: 2), .divider, .trash,
      ])
    let two = DockItems.addingWidget("monitor.cpu", columns: 1, to: one)
    let tail: [DockItem] = [
      .widget(id: "islands.clock", columns: 2), .widget(id: "monitor.cpu", columns: 1), .divider, .trash,
    ]
    #expect(Array(two.suffix(4)) == tail)
    #expect(DockItems.addingWidget("monitor.cpu", columns: 2, to: two) == two)
  }

  @Test("removing the last widget gives the dock back without extra dividers")
  func removing() {
    let added = DockItems.addingWidget("islands.clock", columns: 2, to: pinned)
    #expect(DockItems.removingWidget("islands.clock", from: added) == pinned)
  }

  @Test("a widget moves one place at a time, resizes, and the dock stays tidy")
  func movingAndResizing() {
    let added = DockItems.addingWidget("islands.clock", columns: 2, to: pinned)
    let moved = DockItems.movingWidget("islands.clock", by: -1, in: added)
    #expect(
      moved == [
        .app("com.apple.finder"), .app("com.apple.Music"), .divider, .runningApps,
        .widget(id: "islands.clock", columns: 2), .divider, .trash,
      ])
    let resized = DockItems.resizingWidget("islands.clock", columns: 1, in: moved)
    #expect(resized.contains(.widget(id: "islands.clock", columns: 1)))
    #expect(DockItems.movingWidget("nope", by: 1, in: added) == added)
  }

  @Test("widgets become tiles with their drawn width; unavailable ones leave no gap")
  func tiles() {
    let items = DockItems.addingWidget("islands.clock", columns: 2, to: pinned)
    let names = ["com.apple.finder": "Finder", "com.apple.Music": "Music"]
    let shown = DockItems.tiles(
      items: items, running: [], installedName: { names[$0] },
      widget: { id, columns in id == "islands.clock" ? ("Clock", columns) : nil })
    #expect(
      shown.map(\.id) == [
        "app:com.apple.finder", "app:com.apple.Music", "divider:2", "widget:islands.clock", "divider:6", "trash",
      ])
    #expect(shown[3].shape == .tile(columns: 2))
    #expect(shown[3].name == "Clock")
    let hidden = DockItems.tiles(items: items, running: [], installedName: { names[$0] })
    #expect(hidden.map(\.id) == ["app:com.apple.finder", "app:com.apple.Music", "divider:2", "trash"])
  }

  @Test("only one-row sizes count; side edges show small widgets only")
  func widths() {
    #expect(DockWidgets.columnsAllowed([.wide, .small, .large]) == [1, 2])
    #expect(DockWidgets.columnsAllowed([.large, .extraWide]).isEmpty)
    #expect(DockWidgets.columns(saved: 2, allowed: [1, 2], edge: .bottom) == 2)
    #expect(DockWidgets.columns(saved: 2, allowed: [1], edge: .bottom) == 1)
    #expect(DockWidgets.columns(saved: 1, allowed: [2], edge: .bottom) == 2)
    #expect(DockWidgets.columns(saved: 2, allowed: [1, 2], edge: .left) == 1)
    #expect(DockWidgets.columns(saved: 2, allowed: [2], edge: .right) == nil)
    #expect(DockWidgets.columns(saved: 1, allowed: [], edge: .bottom) == nil)
  }

  @Test("the camera mirror and two-row-only widgets stay out of the dock")
  func eligibility() {
    let mirror = WidgetDescriptor(
      id: "islands.mirror", nameKey: "Mirror", symbol: "camera", sizes: [.large, .wide], moduleID: "islands")
    let apps = WidgetDescriptor(
      id: "sound.apps", nameKey: "App Volume", symbol: "slider.horizontal.3", sizes: [.large], moduleID: "sound")
    let clock = WidgetDescriptor(
      id: "islands.clock", nameKey: "Clock", symbol: "clock", sizes: [.wide, .small, .large], moduleID: "islands")
    #expect(!DockWidgets.canShow(mirror))
    #expect(!DockWidgets.canShow(apps))
    #expect(DockWidgets.canShow(clock))
  }

  @Test("a saved dock with widgets reads back; older settings keep the widget defaults")
  func saving() throws {
    let items = DockItems.addingWidget("islands.clock", columns: 2, to: pinned)
    let data = try JSONEncoder().encode(items)
    #expect(try JSONDecoder().decode([DockItem].self, from: data) == items)

    let old = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"edge":"left"}"#.utf8))
    #expect(old.widgetOpacity == 0.2)
    #expect(old.widgetAccent == .own)
    let wild = try JSONDecoder().decode(
      DockSettings.self, from: Data(#"{"widgetOpacity":3,"widgetAccent":"chartreuse"}"#.utf8))
    #expect(wild.widgetOpacity == DockSettings.widgetOpacityRange.upperBound)
    #expect(wild.widgetAccent == .own)
  }

  @Test("a click on a widget shows its details unless the settings say otherwise")
  func widgetClick() throws {
    let old = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"edge":"left"}"#.utf8))
    #expect(old.widgetClick == .showDetail)
    let wild = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"widgetClick":"explode"}"#.utf8))
    #expect(wild.widgetClick == .showDetail)
    var settings = DockSettings()
    settings.widgetClick = .openApp
    let back = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(back.widgetClick == .openApp)
  }
}
