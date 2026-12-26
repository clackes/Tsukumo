// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Testing

@testable import Dock

/// DockFix 5.4: an app dragged onto an app folder goes in; drops land where the tiles
/// are drawn, at an end of a full-width bar or scrolled.
@Suite("Drops onto app folders and along the bar")
@MainActor
struct DockAppFolderDropTests {
  private let screen = CGRect(x: 0, y: 0, width: 600, height: 400)
  private let app = DockTile(id: "app:a", kind: .app(bundleID: "a"), name: "A")
  private let folder = DockTile(id: DockAppFolder.tileID("f"), kind: .appFolder(id: "f", apps: ["b"]), name: "F")
  private let trash = DockTile(id: "trash", kind: .trash, name: "Trash")

  private func view(_ tiles: [DockTile], settings: DockSettings = DockSettings()) -> DockBarView {
    let geometry = DockGeometry(settings: settings, tiles: tiles, screen: screen)
    let view = DockBarView(frame: CGRect(origin: .zero, size: geometry.expandedFrame.size))
    view.content = DockBarView.Content(
      settings: settings, tiles: tiles, metrics: geometry.metrics, launching: [], trashIsFull: false,
      barLength: settings.look.fullWidth ? geometry.restFrame.width : nil, scrollRange: geometry.scrollRange)
    return view
  }

  /// A point at `fraction` of the tile at `index`, along the bar, on the icons.
  private func point(in view: DockBarView, index: Int, fraction: Double) throws -> CGPoint {
    let layout = try #require(view.currentLayout)
    let slot = layout.slots[index]
    let main = view.restStart + layout.start + slot.offset + slot.length * fraction
    return view.axes.point(main: main, cross: view.content.metrics.padding + 10)
  }

  @Test("the middle half of a tile takes the drop")
  func middle() {
    #expect(!DockDrag.isOverMiddle(along: 12, offset: 0, length: 52))
    #expect(DockDrag.isOverMiddle(along: 13, offset: 0, length: 52))
    #expect(DockDrag.isOverMiddle(along: 39, offset: 0, length: 52))
    #expect(!DockDrag.isOverMiddle(along: 40, offset: 0, length: 52))
  }

  @Test("an app over a folder's middle goes in; elsewhere, or another kind, does not")
  func target() throws {
    let view = view([app, folder, trash])
    #expect(view.appFolderTarget(at: try point(in: view, index: 1, fraction: 0.5), for: app) == "f")
    #expect(view.appFolderTarget(at: try point(in: view, index: 1, fraction: 0.1), for: app) == nil)
    #expect(view.appFolderTarget(at: try point(in: view, index: 1, fraction: 0.5), for: trash) == nil)
    #expect(view.appFolderTarget(at: try point(in: view, index: 0, fraction: 0.5), for: app) == nil)
  }

  @Test("the app joins the folder and leaves the bar")
  func moving() {
    let items: [DockItem] = [
      .app(DockItems.finder), .app("a"), .appFolder(id: "f", name: "F", apps: ["b"]), .divider, .runningApps,
      .divider, .trash,
    ]
    let moved = DockAppFolder.movingApp("a", intoFolder: "f", in: items)
    #expect(!moved.contains(.app("a")))
    #expect(moved.contains(.appFolder(id: "f", name: "F", apps: ["b", "a"])))
    #expect(
      DockAppFolder.movingApp("b", intoFolder: "f", in: items).contains(.appFolder(id: "f", name: "F", apps: ["b"])))
  }

  @Test("on a full-width bar aligned to its start, a drop near the start lands first")
  func aligned() throws {
    var settings = DockSettings()
    settings.look.fullWidth = true
    settings.look.alignment = .leading
    let tiles = [app, folder, DockTile(id: "app:c", kind: .app(bundleID: "c"), name: "C"), trash]
    let view = view(tiles, settings: settings)
    // Just right of the second tile's centre, dragging the third: it lands after the
    // first two (a centred count put it first: the tiles are drawn at the bar's start).
    let near = try point(in: view, index: 1, fraction: 0.6)
    #expect(view.dropTarget(at: near, excluding: 2).destination == 2)
  }

  @Test("on a scrolled bar, a drop lands where the tiles are drawn")
  func scrolled() throws {
    var settings = DockSettings()
    settings.overflow = .scroll
    let tiles = (0..<12).map { DockTile(id: "app:\($0)", kind: .app(bundleID: "\($0)"), name: "") } + [trash]
    let view = view(tiles, settings: settings)
    for _ in 0..<40 {
      let event = try #require(
        CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -3, wheel2: 0, wheel3: 0))
      view.scrollWheel(with: try #require(NSEvent(cgEvent: event)))
    }
    #expect(view.scrollOffset > 0)
    // Just right of the tenth tile's centre, nothing excluded: the drop goes after it.
    let after = try point(in: view, index: 9, fraction: 0.6)
    #expect(view.dropTarget(at: after, excluding: nil).destination == 10)
  }
}
