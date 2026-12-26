// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// Dragging tiles along the bar, off it and dropping things between tiles (phase 3).
@Suite("Dock dragging")
@MainActor
struct DockDragTests {
  private let names = ["com.apple.finder": "Finder", "com.apple.Music": "Music", "com.apple.mail": "Mail"]
  /// Finder, Music, Mail | Terminal (running, not kept) | Clock | Trash.
  private var items: [DockItem] {
    DockItems.addingWidget(
      "islands.clock", columns: 2, to: DockItems.defaults(pinned: ["com.apple.Music", "com.apple.mail"]))
  }

  private func tiles(_ items: [DockItem]) -> [DockTile] {
    DockItems.tiles(
      items: items, running: [RunningApp(bundleID: "com.apple.Terminal", name: "Terminal")],
      installedName: { names[$0] }, widget: { _, columns in ("Clock", columns) }, folderName: { _ in "Folder" })
  }

  @Test("tiles know the saved item they come from")
  func itemIndices() {
    let shown = tiles(items)
    #expect(
      shown.map(\.id) == [
        "app:com.apple.finder", "app:com.apple.Music", "app:com.apple.mail", "divider:3", "app:com.apple.Terminal",
        "divider:5", "widget:islands.clock", "divider:7", "trash",
      ])
    #expect(shown.map(\.itemIndex) == [0, 1, 2, 3, 4, 5, 6, 7, 8])
  }

  @Test("a kept app moves; Finder stays first")
  func movingApps() {
    let shown = tiles(items)
    let moved = DockItems.moving(tileAt: 2, to: 1, tiles: shown, items: items)
    let head: [DockItem] = [.app("com.apple.finder"), .app("com.apple.mail"), .app("com.apple.Music")]
    #expect(Array(moved.prefix(3)) == head)
    #expect(DockItems.moving(tileAt: 1, to: 0, tiles: shown, items: items) == items)
    #expect(DockItems.moving(tileAt: 0, to: 3, tiles: shown, items: items) == items)
  }

  @Test("a running app dropped among the kept ones becomes kept there")
  func keepingRunningApp() {
    let shown = tiles(items)
    let kept = DockItems.moving(tileAt: 4, to: 2, tiles: shown, items: items)
    #expect(
      Array(kept.prefix(4)) == [
        .app("com.apple.finder"), .app("com.apple.Music"), .app("com.apple.Terminal"), .app("com.apple.mail"),
      ])
    #expect(tiles(kept).first { $0.id == "app:com.apple.Terminal" }?.isPinned == true)
  }

  @Test("a widget moves anywhere before the Trash")
  func movingWidget() {
    let shown = tiles(items)
    let first = DockItems.moving(tileAt: 6, to: 1, tiles: shown, items: items)
    let head: [DockItem] = [
      .app("com.apple.finder"), .widget(id: "islands.clock", columns: 2), .app("com.apple.Music"),
    ]
    #expect(Array(first.prefix(3)) == head)
    let last = DockItems.moving(tileAt: 6, to: 8, tiles: shown, items: items)
    #expect(last.last == .trash)
    #expect(last[last.count - 2] == .widget(id: "islands.clock", columns: 2))
  }

  @Test("dragged off the dock: kept apps, widgets and folders leave; Finder and running apps stay")
  func removing() throws {
    let withFolder = DockItems.inserting(.folder(path: "/tmp/f"), at: 8, tiles: tiles(items), items: items)
    let shown = tiles(withFolder)
    let byID = Dictionary(uniqueKeysWithValues: shown.map { ($0.id, $0) })
    let music = try #require(byID["app:com.apple.Music"])
    #expect(!DockItems.removing(music, from: withFolder).contains(.app("com.apple.Music")))
    let clock = try #require(byID["widget:islands.clock"])
    #expect(DockItems.removing(clock, from: withFolder).allSatisfy { $0.widgetID == nil })
    let folder = try #require(byID["folder:/tmp/f"])
    #expect(!DockItems.removing(folder, from: withFolder).contains(.folder(path: "/tmp/f")))
    for id in ["app:com.apple.finder", "app:com.apple.Terminal", "trash"] {
      let tile = try #require(byID[id])
      #expect(DockItems.removing(tile, from: withFolder) == withFolder)
    }
  }

  @Test("an app or folder dropped between tiles joins there, once, never before Finder or after the Trash")
  func inserting() {
    let shown = tiles(items)
    let app = DockItems.inserting(.app("com.apple.Notes"), at: 0, tiles: shown, items: items)
    #expect(app[1] == .app("com.apple.Notes"))
    #expect(DockItems.inserting(.app("com.apple.Music"), at: 3, tiles: shown, items: items) == items)
    let folder = DockItems.inserting(.folder(path: "/tmp/f"), at: 20, tiles: shown, items: items)
    #expect(folder.last == .trash)
    #expect(folder[folder.count - 2] == .folder(path: "/tmp/f"))
    #expect(tiles(folder).contains { $0.id == "folder:/tmp/f" && $0.name == "Folder" })
  }
}
