// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// "Never Show in Dock" (DockFix's Hidden Apps).
@Suite("Dock hidden apps")
@MainActor
struct DockHiddenAppsTests {
  private let names = ["com.apple.finder": "Finder", "com.apple.Music": "Music"]
  private let running = [
    RunningApp(bundleID: "com.apple.Terminal", name: "Terminal"),
    RunningApp(bundleID: "com.apple.Music", name: "Music"),
  ]

  @Test("a hidden app gets no tile while it runs; a kept app still shows")
  func tiles() {
    let items = DockItems.defaults(pinned: ["com.apple.Music"])
    let shown = DockItems.tiles(
      items: items, running: running, hidden: ["com.apple.Terminal", "com.apple.Music"], installedName: { names[$0] })
    #expect(shown.compactMap(\.bundleID) == ["com.apple.finder", "com.apple.Music"])
  }

  @Test("hiding a kept app takes it out of the dock, once; Finder cannot be hidden")
  func hiding() {
    let items = DockItems.defaults(pinned: ["com.apple.Music"])
    let hidden = DockItems.hiding("com.apple.Music", items: items, hidden: [])
    #expect(!hidden.items.contains(.app("com.apple.Music")))
    #expect(hidden.hidden == ["com.apple.Music"])
    #expect(
      DockItems.hiding("com.apple.Music", items: hidden.items, hidden: hidden.hidden).hidden == ["com.apple.Music"])
    let finder = DockItems.hiding(DockItems.finder, items: items, hidden: [])
    #expect(finder.items == items)
    #expect(finder.hidden.isEmpty)
  }

  @Test("the list is saved with the settings; older saves have none")
  func saved() throws {
    #expect(try JSONDecoder().decode(DockSettings.self, from: Data("{}".utf8)).hiddenApps.isEmpty)
    var settings = DockSettings()
    settings.hiddenApps = ["com.apple.Terminal"]
    let data = try JSONEncoder().encode(settings)
    #expect(try JSONDecoder().decode(DockSettings.self, from: data).hiddenApps == ["com.apple.Terminal"])
  }
}
