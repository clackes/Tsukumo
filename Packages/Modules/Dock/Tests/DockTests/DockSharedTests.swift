// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Testing

@testable import Dock

@Suite("The dock and the shared list")
struct DockSharedTests {
  private let items: [DockItem] = [
    .app(DockItems.finder), .app("a"), .app("b"), .folder(path: "/x"), .app("c"),
    .appFolder(id: "f", name: "Apps", apps: ["d", "e"]), .divider, .runningApps, .divider, .trash,
  ]

  @Test("the list is the apps on the bar and in folders, without Finder")
  func favorites() {
    #expect(DockItems.favorites(in: items) == ["a", "b", "c", "d", "e"])
    #expect(DockItems.applying(DockItems.favorites(in: items), to: items) == items)
  }

  @Test("apps leave, join and change order; everything else stays")
  func applying() {
    let changed = DockItems.applying(["c", "a", "e", "new"], to: items)
    #expect(
      changed == [
        .app(DockItems.finder), .app("c"), .app("a"), .folder(path: "/x"), .app("new"),
        .appFolder(id: "f", name: "Apps", apps: ["e"]), .divider, .runningApps, .divider, .trash,
      ])
    #expect(DockItems.applying([], to: items).filter { $0 == .trash || $0 == .runningApps }.count == 2)
  }

  @Test("at the start, changes made on either side since they last agreed are kept")
  func merging() {
    #expect(DockItems.merging(dock: ["a", "b"], known: ["a", "b"], shared: ["b", "x"]) == ["b", "x"])
    // An older Tsukumo added "n" and removed "b"; the list gained "x" and lost "a".
    #expect(DockItems.merging(dock: ["a", "n"], known: ["a", "b"], shared: ["b", "x"]) == ["n", "x"])
  }

  @Test("the shared look goes in and out of the dock's settings unchanged")
  func look() {
    var look = WidgetLook()
    look.background = 0.4
    look.accent = .orange
    look.corners = 9
    look.clock.seconds = true
    look.nowPlayingGlass = true
    look.musicApp = .spotify
    var settings = DockSettings()
    settings.widgetLook = look
    #expect(settings.widgetLook == look && settings.clamped.widgetLook == look)
  }
}
