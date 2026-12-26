// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// Single files in the dock (DockFix's file items).
@Suite("Dock file items")
@MainActor
struct DockFileItemsTests {
  private let items: [DockItem] = [.app(DockItems.finder), .divider, .runningApps, .divider, .trash]

  @Test("a file joins once, before the Trash's group, named as the Finder names it")
  func adding() {
    let added = DockItems.addingFile("/tmp/report.pdf", to: items)
    #expect(
      added == [.app(DockItems.finder), .divider, .runningApps, .file(path: "/tmp/report.pdf"), .divider, .trash])
    #expect(DockItems.addingFile("/tmp/report.pdf", to: added) == added)
    #expect(DockItems.addingFile("", to: items) == items)
    let tiles = DockItems.tiles(
      items: added, running: [], installedName: { _ in "Finder" },
      folderName: { $0 == "/tmp/report.pdf" ? "report.pdf" : nil })
    let tile = tiles.first { $0.kind == .file(path: "/tmp/report.pdf") }
    #expect(tile?.name == "report.pdf")
    #expect(tile?.id == "file:/tmp/report.pdf")
    #expect(tile?.shape == .app)
  }

  @Test("a file that is gone shows no tile but stays saved")
  func missing() {
    let added = DockItems.addingFile("/tmp/gone.txt", to: items)
    let tiles = DockItems.tiles(items: added, running: [], installedName: { _ in "Finder" }, folderName: { _ in nil })
    #expect(!tiles.contains { $0.kind == .file(path: "/tmp/gone.txt") })
    #expect(added.contains(.file(path: "/tmp/gone.txt")))
  }

  @Test("a file moves along the bar and leaves it like a folder")
  func dragging() throws {
    let file = DockItem.file(path: "/tmp/notes.txt")
    let all = [DockItem.app(DockItems.finder), .app("test.mail"), file, .divider, .trash]
    let tiles = DockItems.tiles(items: all, running: [], installedName: { $0 }, folderName: { _ in "notes.txt" })
    let index = try #require(tiles.firstIndex { $0.kind == .file(path: "/tmp/notes.txt") })
    #expect(DockItems.canDrag(tiles[index]) && DockItems.canRemove(tiles[index]))
    #expect(DockItems.moving(tileAt: index, to: 1, tiles: tiles, items: all).firstIndex(of: file) == 1)
    #expect(!DockItems.removing(tiles[index], from: all).contains(file))
  }

  @Test("DockFix's files come along, by path or by file URL")
  func dockFixImport() throws {
    let file = Data(
      #"""
      {"schemaVersion": 1,
       "items": [
        {"id": "1", "kind": "file", "config": {"path": "/Users/me/Plan.numbers"}},
        {"id": "2", "kind": "file", "config": {"url": "file:///Users/me/Notes.txt"}},
        {"id": "3", "kind": "folder", "config": {"path": "/Users/me/Downloads"}},
        {"id": "4", "kind": "trash", "config": {}}
       ]}
      """#.utf8)
    let result = try #require(DockFixImport.read(file, over: DockSettings()))
    #expect(result.items.contains(.file(path: "/Users/me/Plan.numbers")))
    #expect(result.items.contains(.file(path: "/Users/me/Notes.txt")))
    #expect(result.items.contains(.folder(path: "/Users/me/Downloads")))
    #expect(result.skipped == 0)
  }
}
