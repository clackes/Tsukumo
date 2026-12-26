// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import Testing

@testable import Dock

/// DockFix's app folders: apps on one tile, kept by the dock, opened as a grid.
@Suite("App folders")
@MainActor
struct DockAppFoldersTests {
  private let base: [DockItem] = [
    .app(DockItems.finder), .app("com.apple.Safari"), .divider, .runningApps, .divider, .trash,
  ]

  @Test("an app folder becomes one tile the size of an app, that can move and leave")
  func tile() throws {
    let items = base + [] as [DockItem]
    let folder = DockItem.appFolder(id: "f1", name: "Work", apps: ["com.apple.mail", "com.apple.Notes"])
    var withFolder = items
    withFolder.insert(folder, at: 2)
    let tiles = DockItems.tiles(items: withFolder, running: [], installedName: { _ in "App" })
    let tile = try #require(tiles.first { $0.id == "appfolder:f1" })
    #expect(tile.kind == .appFolder(id: "f1", apps: ["com.apple.mail", "com.apple.Notes"]))
    #expect(tile.name == "Work")
    #expect(tile.shape == .app)
    #expect(DockItems.canMove(tile) && DockItems.canRemove(tile))
    #expect(DockItems.removing(tile, from: withFolder) == items)
  }

  @Test("a new folder sits before the Trash's group, its apps once each, its name free")
  func adding() {
    let first = DockAppFolder.adding(apps: ["a", "b", "a"], id: "f1", to: base)
    #expect(
      first == [
        .app(DockItems.finder), .app("com.apple.Safari"), .divider, .runningApps,
        .appFolder(id: "f1", name: "Apps", apps: ["a", "b"]), .divider, .trash,
      ])
    let second = DockAppFolder.adding(apps: ["c"], id: "f2", to: first)
    #expect(DockAppFolder.folder("f2", in: second)?.name == "Apps 2")
    #expect(DockAppFolder.adding(apps: [], to: base) == base)
  }

  @Test("apps join and leave a folder; a name is trimmed, an empty one ignored")
  func editing() {
    var items = DockAppFolder.adding(apps: ["a", "b"], id: "f1", to: base)
    items = DockAppFolder.addingApps(["b", "c"], toFolder: "f1", in: items)
    #expect(DockAppFolder.folder("f1", in: items)?.apps == ["a", "b", "c"])
    items = DockAppFolder.removingApp("a", fromFolder: "f1", in: items)
    #expect(DockAppFolder.folder("f1", in: items)?.apps == ["b", "c"])
    items = DockAppFolder.renaming("f1", to: "  Design  ", in: items)
    #expect(DockAppFolder.folder("f1", in: items)?.name == "Design")
    #expect(DockAppFolder.renaming("f1", to: "   ", in: items) == items)
    #expect(DockAppFolder.folder("nope", in: items) == nil)
  }

  @Test("the tile shows one, four or nine icons in a grid")
  func picture() throws {
    #expect([0, 1, 2, 4, 5, 9, 12].map(DockAppFolder.gridSide) == [1, 1, 2, 2, 3, 3, 3])
    let red = try #require(Self.square(red: 1))
    let image = try #require(DockAppFolder.image(icons: [red, red, red, red], pixels: 128))
    #expect(image.width == 128 && image.height == 128)
  }

  @Test("saved and read back")
  func coding() throws {
    let item = DockItem.appFolder(id: "f1", name: "Work", apps: ["a", "b"])
    let data = try JSONEncoder().encode([item])
    #expect(try JSONDecoder().decode([DockItem].self, from: data) == [item])
  }

  @Test("DockFix's app folders come along, with a list or text of apps")
  func imported() throws {
    let file = #"""
      {"items": [
        {"kind": "appFolder", "config": {"label": "Work", "bundleIDs": ["com.apple.mail", "com.apple.Notes"]}},
        {"kind": "appFolder", "config": {"bundleIDs": "com.apple.Music, com.apple.TV"}},
        {"kind": "appFolder", "config": {}}
      ]}
      """#
    let result = try #require(DockFixImport.read(Data(file.utf8), over: DockSettings()))
    let folders = result.items.compactMap { item -> (String, [String])? in
      if case .appFolder(_, let name, let apps) = item { return (name, apps) }
      return nil
    }
    #expect(folders.map(\.0) == ["Work", "Apps"])
    #expect(folders.map(\.1) == [["com.apple.mail", "com.apple.Notes"], ["com.apple.Music", "com.apple.TV"]])
    #expect(result.skipped == 1)
  }

  private static func square(red: CGFloat) -> CGImage? {
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard
      let context = CGContext(
        data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.setFillColor(CGColor(red: red, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
    return context.makeImage()
  }
}
