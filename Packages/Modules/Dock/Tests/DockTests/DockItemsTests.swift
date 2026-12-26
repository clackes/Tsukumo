// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import DockSystem
import Foundation
import Testing

@testable import Dock

/// `com.apple.dock` as a dictionary.
final class FakeDockPreferences: DockPreferences {
  var values: [String: Any] = [:]
  var synchronizations = 0

  func value(_ key: String) -> Any? { values[key] }
  func set(_ key: String, _ value: Any?) { values[key] = value }
  func synchronize() { synchronizations += 1 }
}

@Suite("Dock items")
@MainActor
struct DockItemsTests {
  private let installed = ["com.apple.finder": "Finder", "com.apple.Music": "Music", "com.apple.mail": "Mail"]

  @Test("the pinned apps come from Apple's Dock, in order, Finder first and once")
  func importing() {
    let preferences = FakeDockPreferences()
    preferences.values["persistent-apps"] = [
      ["tile-data": ["bundle-identifier": "com.apple.Music"]],
      ["tile-data": ["file-label": "no bundle"]],
      ["tile-data": ["bundle-identifier": "com.apple.finder"]],
      ["tile-data": ["bundle-identifier": "com.apple.mail"]],
    ]
    let pinned = DockItems.pinnedBundleIDs(from: preferences)
    #expect(pinned == ["com.apple.Music", "com.apple.finder", "com.apple.mail"])
    #expect(
      DockItems.defaults(pinned: pinned) == [
        .app("com.apple.finder"), .app("com.apple.Music"), .app("com.apple.mail"), .divider, .runningApps, .divider,
        .trash,
      ])
    #expect(DockItems.pinnedBundleIDs(from: FakeDockPreferences()).isEmpty)
  }

  @Test("running apps that are not pinned fill the group; empty groups leave one divider")
  func expanding() {
    let items = DockItems.defaults(pinned: ["com.apple.Music", "com.gone.app"])
    let running = [
      RunningApp(bundleID: "com.apple.Music", name: "Music"),
      RunningApp(bundleID: "com.apple.Terminal", name: "Terminal"),
    ]
    let tiles = DockItems.tiles(items: items, running: running) { installed[$0] }
    #expect(
      tiles.map(\.id) == [
        "app:com.apple.finder", "app:com.apple.Music", "divider:3", "app:com.apple.Terminal", "divider:5", "trash",
      ])
    #expect(tiles[1].isRunning && tiles[1].isPinned)
    #expect(tiles[3].isRunning && !tiles[3].isPinned)
    #expect(!tiles[0].isRunning)

    let alone = DockItems.tiles(items: items, running: []) { installed[$0] }
    #expect(alone.map(\.id) == ["app:com.apple.finder", "app:com.apple.Music", "divider:3", "trash"])
  }

  @Test("dividers at the ends or side by side are dropped")
  func dividers() {
    let divider = { (id: String) in DockTile(id: id, kind: .divider, name: "") }
    let app = DockTile(id: "app:a", kind: .app(bundleID: "a"), name: "A")
    let tiles = [divider("d0"), app, divider("d1"), divider("d2"), app, divider("d3")]
    #expect(DockItems.collapsingDividers(tiles).map(\.id) == ["app:a", "d1", "app:a"])
  }

  @Test("keeping and removing apps; Finder always stays")
  func pinning() {
    let items = DockItems.defaults(pinned: ["com.apple.Music"])
    let kept = DockItems.pinning("com.apple.Terminal", in: items)
    #expect(kept[2] == .app("com.apple.Terminal"))
    #expect(DockItems.pinning("com.apple.Terminal", in: kept) == kept)
    #expect(DockItems.unpinning("com.apple.Terminal", in: kept) == items)
    #expect(DockItems.unpinning(DockItems.finder, in: items) == items)
  }

  @Test("settings: missing keys keep their defaults, numbers are clamped")
  func settings() throws {
    let json = Data(#"{"iconSize": 200, "amount": 0.5, "edge": "left"}"#.utf8)
    let decoded = try JSONDecoder().decode(DockSettings.self, from: json)
    #expect(decoded.iconSize == 96)
    #expect(decoded.amount == 1)
    #expect(decoded.edge == .left)
    #expect(decoded.reach == 2)
    #expect(decoded.hidesSystemDock)
    let round = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(decoded))
    #expect(round == decoded)
  }

  @Test("an app the dock opened bounces until it appears, then until it has finished launching")
  func launching() {
    let now = Date()
    let clicked = ["com.apple.Music": now]
    var state = RunningApps.launchState(running: [], pending: clicked, now: now)
    #expect(state.launching == ["com.apple.Music"])
    let starting = [RunningApp(bundleID: "com.apple.Music", name: "Music", isFinishedLaunching: false)]
    state = RunningApps.launchState(running: starting, pending: state.pending, now: now)
    #expect(state.launching == ["com.apple.Music"])
    #expect(state.pending.isEmpty)
    let finished = [RunningApp(bundleID: "com.apple.Music", name: "Music")]
    #expect(RunningApps.launchState(running: finished, pending: state.pending, now: now).launching.isEmpty)
    let late = now.addingTimeInterval(RunningApps.pendingLimit + 1)
    #expect(RunningApps.launchState(running: [], pending: clicked, now: late).launching.isEmpty)
  }

  @Test("the window sits on its edge, centred, and grows away from it")
  func geometry() {
    let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)
    let tiles = (0..<8).map { DockTile(id: "app:\($0)", kind: .app(bundleID: "\($0)"), name: "") }
    var settings = DockSettings()
    let bottom = DockGeometry(settings: settings, tiles: tiles, screen: screen)
    #expect(bottom.restFrame == CGRect(x: 616, y: 8, width: 478, height: 72))
    #expect(bottom.expandedFrame.minY == 8)
    #expect(abs(bottom.expandedFrame.midX - bottom.restFrame.midX) <= 1)
    #expect(bottom.expandedFrame.height > 52 * 1.35 + 10)
    settings.edge = .right
    let right = DockGeometry(settings: settings, tiles: tiles, screen: screen)
    #expect(right.restFrame.maxX == 1702)
    #expect(right.expandedFrame.maxX == 1702)
    #expect(right.restFrame.height == 478)
  }
}
