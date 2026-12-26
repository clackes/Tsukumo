// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// DockFix's "Show open disk images": beside the Trash, ejected by a drop on it.
@Suite("Open disk images")
@MainActor
struct DockDiskImagesTests {
  private let images = [
    DiskImage(path: "/Volumes/Installer", name: "Installer"), DiskImage(path: "/Volumes/Photos", name: "Photos"),
  ]
  private let items: [DockItem] = [.app("com.apple.finder"), .divider, .runningApps, .divider, .trash]

  @Test("just before the Trash, after a divider, or with the minimised windows")
  func placed() {
    let tiles = DockItems.tiles(items: items, running: [], installedName: { $0 }, diskImages: images)
    #expect(tiles.suffix(3).map(\.id) == ["image:/Volumes/Installer", "image:/Volumes/Photos", "trash"])
    #expect(tiles.dropLast(3).last?.isDivider == true)
    #expect(tiles.first { $0.isDiskImage }?.name == "Installer")
    let windows = [MinimizedWindow(id: "window:0", title: "Notes", bundleID: nil)]
    let both = DockItems.tiles(
      items: items, running: [], installedName: { $0 }, minimized: windows, diskImages: images)
    #expect(both.suffix(4).map(\.id) == ["window:0", "image:/Volumes/Installer", "image:/Volumes/Photos", "trash"])
    #expect(both.dropLast(4).last?.isDivider == true)
    #expect(both.filter(\.isDivider).count == 1)
    #expect(!DockItems.tiles(items: items, running: [], installedName: { $0 }).contains { $0.isDiskImage })
  }

  @Test("dragged only to the Trash: it never moves along the bar nor changes the saved dock")
  func dragging() throws {
    let tiles = DockItems.tiles(items: items, running: [], installedName: { $0 }, diskImages: images)
    let index = try #require(tiles.firstIndex { $0.isDiskImage })
    #expect(DockItems.canDrag(tiles[index]))
    #expect(!DockItems.canMove(tiles[index]))
    #expect(DockItems.canRemove(tiles[index]))
    #expect(DockItems.moving(tileAt: index, to: 0, tiles: tiles, items: items) == items)
    #expect(DockItems.removing(tiles[index], from: items) == items)
  }

  @Test("a disk image is told by its device model")
  func model() {
    #expect(DiskImages.isDiskImage(model: "Disk Image"))
    #expect(DiskImages.isDiskImage(model: "Disk Image "))
    #expect(!DiskImages.isDiskImage(model: "APPLE SSD AP0256Z"))
    #expect(!DiskImages.isDiskImage(model: nil))
  }

  @Test("off by default, kept, and DockFix's switch comes along")
  func setting() throws {
    #expect(!DockSettings().showsDiskImages)
    var settings = DockSettings()
    settings.showsDiskImages = true
    #expect(try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings)).showsDiskImages)
    let file = #"{"items": [], "behavior": {"showsDiskImages": true}}"#
    #expect(try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings.showsDiskImages)
  }
}
