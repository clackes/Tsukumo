// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import Testing

@testable import Dock

/// DockFix's "distinguish minimized": an app with every window minimised gets a
/// fainter mark, and its icon as chosen.
@Suite("Minimized apps' marks")
@MainActor
struct DockMinimizedAppsTests {
  private let running = [
    RunningApp(bundleID: "com.apple.Terminal", name: "Terminal", isActive: true),
    RunningApp(bundleID: "com.apple.Notes", name: "Notes", isMinimized: true),
    RunningApp(bundleID: "com.apple.Music", name: "Music", isHidden: true, isMinimized: true),
  ]

  private func tiles(_ marks: DockAppMarks) -> [String: DockTile] {
    let tiles = DockItems.tiles(
      items: [.app("com.apple.Terminal"), .runningApps, .trash], running: running, installedName: { $0 },
      marks: marks)
    return Dictionary(uniqueKeysWithValues: tiles.map { ($0.id, $0) })
  }

  @Test("off by default, the icon as it is; kept within range")
  func defaults() throws {
    let settings = DockSettings()
    #expect(!settings.marksMinimizedApps)
    #expect(settings.minimizedIconOpacity == 1)
    #expect(!settings.minimizedIconGray)
    #expect(!tiles(settings.marks).values.contains { $0.isAppMinimized })
    let odd = try JSONDecoder().decode(
      DockSettings.self,
      from: Data(#"{"marksMinimizedApps": true, "minimizedIconOpacity": 5, "minimizedIconGray": true}"#.utf8))
    #expect(odd.marksMinimizedApps)
    #expect(odd.minimizedIconOpacity == 1)
    #expect(odd.minimizedIconGray)
  }

  @Test("a minimised app's tile is marked, with its icon as chosen; a hidden app stays hidden")
  func applied() {
    let marks = DockAppMarks(hidden: true, minimized: true, minimizedIconOpacity: 0.6, minimizedIconGray: true)
    let marked = tiles(marks)
    #expect(marked["app:com.apple.Notes"]?.isAppMinimized == true)
    #expect(marked["app:com.apple.Notes"]?.iconOpacity == 0.6)
    #expect(marked["app:com.apple.Notes"]?.iconIsGray == true)
    #expect(marked["app:com.apple.Terminal"]?.isAppMinimized == false)
    #expect(marked["app:com.apple.Music"]?.isAppMinimized == false)
    #expect(marked["app:com.apple.Music"]?.isAppHidden == true)
    #expect(marked["app:com.apple.Music"]?.iconOpacity == 0.5)
  }

  @Test("the mark is fainter, as DockFix's 25% against 55%; the front app's stays opaque")
  func fainter() {
    let ink = CGColor(gray: 0, alpha: 1)
    var look = DockLook()
    look.markOpacity = 0.55
    #expect(abs(look.markInk(over: ink, minimized: true).alpha - 0.25) < 0.001)
    #expect(look.markInk(over: ink, front: true, minimized: true).alpha == 1)
  }

  @Test("only apps owning a minimised window and with no other window open")
  func allMinimized() {
    let windows = [
      MinimizedWindow(id: "window:0", title: "A", bundleID: "com.apple.Notes"),
      MinimizedWindow(id: "window:1", title: "B", bundleID: "com.apple.Safari"),
      MinimizedWindow(id: "window:2", title: "C", bundleID: "com.apple.Notes"),
      MinimizedWindow(id: "window:3", title: "D", bundleID: nil),
    ]
    let apps = SystemDockItems.allMinimized(windows) { $0 == "com.apple.Safari" }
    #expect(apps == ["com.apple.Notes"])
  }

  @Test("DockFix's switch and minimised icon come along")
  func imported() throws {
    let file = #"""
      {"items": [], "theme": {"distinguishMinimized": true, "minimizedIcon": {"grayscale": true, "opacity": 0.6}}}
      """#
    let new = try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings
    #expect(new.marksMinimizedApps)
    #expect(new.minimizedIconOpacity == 0.6)
    #expect(new.minimizedIconGray)
  }
}
