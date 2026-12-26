// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// Spacers: empty room in the dock, as DockFix's (`spacer`, width in icons).
@Suite("Dock spacers")
@MainActor
struct DockSpacerTests {
  private let names = ["com.apple.finder": "Finder", "com.apple.Music": "Music"]
  private let metrics = DockMetrics(icon: 52, spacing: 6, padding: 10, dividerWidth: 12, amount: 1.35, reach: 2)
  /// Finder, Music | Terminal (running, not kept) | Trash.
  private var items: [DockItem] { DockItems.defaults(pinned: ["com.apple.Music"]) }

  private func tiles(_ items: [DockItem]) -> [DockTile] {
    DockItems.tiles(
      items: items, running: [RunningApp(bundleID: "com.apple.Terminal", name: "Terminal")],
      installedName: { names[$0] })
  }

  @Test("a spacer is saved with its identifier and width")
  func coding() throws {
    let saved: [DockItem] = [.app("com.apple.finder"), .spacer(id: "a", width: 0.4), .trash]
    let data = try JSONEncoder().encode(saved)
    #expect(try JSONDecoder().decode([DockItem].self, from: data) == saved)
  }

  @Test("a spacer is a nameless tile of empty room, its width kept within bounds")
  func tile() {
    var withSpacers = items
    withSpacers.insert(.spacer(id: "a", width: 0.4), at: 2)
    withSpacers.insert(.spacer(id: "b", width: 9), at: 3)
    let shown = tiles(withSpacers)
    let spacers = shown.filter(\.isSpacer)
    #expect(spacers.map(\.id) == ["spacer:a", "spacer:b"])
    #expect(spacers.map(\.name) == ["", ""])
    #expect(spacers.map(\.shape) == [.spacer(width: 0.4), .spacer(width: DockItem.spacerRange.upperBound)])
    #expect(Magnification.restWidth(.spacer(width: 0.5), metrics: metrics) == 26)
  }

  @Test("Add Spacer puts it right after the tile; from the Trash, just before it")
  func adding() {
    let shown = tiles(items)
    #expect(
      shown.map(\.id) == [
        "app:com.apple.finder", "app:com.apple.Music", "divider:2", "app:com.apple.Terminal",
        "divider:4", "trash",
      ])
    let afterMusic = DockItems.addingSpacer(afterTileAt: 1, tiles: shown, items: items)
    #expect(afterMusic[2].spacerID != nil)
    let afterTerminal = DockItems.addingSpacer(afterTileAt: 3, tiles: shown, items: items)
    #expect(afterTerminal[3] == .runningApps)
    #expect(afterTerminal[4].spacerID != nil)
    let fromTrash = DockItems.addingSpacer(afterTileAt: 5, tiles: shown, items: items)
    #expect(fromTrash.last == .trash)
    #expect(fromTrash[fromTrash.count - 2].spacerID != nil)
    let twice = DockItems.addingSpacer(afterTileAt: 1, tiles: tiles(afterMusic), items: afterMusic)
    #expect(twice.compactMap(\.spacerID).count == 2)
    #expect(
      twice.compactMap { item -> Double? in
        if case .spacer(_, let width) = item { return width }
        return nil
      } == [DockItem.newSpacerWidth, DockItem.newSpacerWidth])
  }

  @Test("a spacer resizes, moves between Finder and the Trash, and goes")
  func editing() throws {
    let start: [DockItem] = [.app("com.apple.finder"), .spacer(id: "a", width: 0.5), .app("com.apple.Music"), .trash]
    #expect(DockItems.resizingSpacer("a", width: 2, in: start)[1] == .spacer(id: "a", width: 2))
    #expect(DockItems.movingSpacer("a", by: -1, in: start) == start)
    let right = DockItems.movingSpacer("a", by: 1, in: start)
    #expect(right[2] == .spacer(id: "a", width: 0.5))
    #expect(DockItems.movingSpacer("a", by: 1, in: right) == right)
    let tile = try #require(tiles(start).first { $0.isSpacer })
    #expect(DockItems.canDrag(tile))
    #expect(DockItems.canRemove(tile))
    #expect(DockItems.removing(tile, from: start) == [.app("com.apple.finder"), .app("com.apple.Music"), .trash])
  }

  @Test("a spacer shrinks with the icons when the bar is too long")
  func fitting() {
    let spaced = Magnification.fittingIcon(shapes: [.app, .spacer(width: 1), .app], metrics: metrics, available: 120)
    let apps = Magnification.fittingIcon(shapes: [.app, .app, .app], metrics: metrics, available: 120)
    #expect(spaced == apps)
    #expect(spaced < metrics.icon)
  }
}
