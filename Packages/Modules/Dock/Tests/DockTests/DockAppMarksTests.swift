// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// DockFix's "distinguish frontmost" and "distinguish hidden": the front app's mark is
/// larger, a hidden app gets a ring and a faded icon.
@Suite("Front and hidden apps' marks")
@MainActor
struct DockAppMarksTests {
  private let running = [
    RunningApp(bundleID: "com.apple.Terminal", name: "Terminal", isActive: true),
    RunningApp(bundleID: "com.apple.Notes", name: "Notes", isHidden: true),
  ]

  private func tiles(_ marks: DockAppMarks) -> [String: DockTile] {
    let tiles = DockItems.tiles(
      items: [.app("com.apple.Terminal"), .runningApps, .trash], running: running, installedName: { $0 },
      marks: marks)
    return Dictionary(uniqueKeysWithValues: tiles.map { ($0.id, $0) })
  }

  @Test("off by default: no tile is marked")
  func off() {
    #expect(!DockSettings().marks.isOn)
    let plain = tiles(DockAppMarks())
    #expect(plain.values.allSatisfy { !$0.isFrontmost && !$0.isAppHidden })
  }

  @Test("each switch marks its own apps, kept or only running")
  func on() {
    let both = tiles(DockAppMarks(front: true, hidden: true))
    #expect(both["app:com.apple.Terminal"]?.isFrontmost == true)
    #expect(both["app:com.apple.Notes"]?.isAppHidden == true)
    #expect(both["app:com.apple.Notes"]?.isFrontmost == false)
    let front = tiles(DockAppMarks(front: true))
    #expect(front["app:com.apple.Notes"]?.isAppHidden == false)
  }

  @Test("the front app's mark is half as large again, on the same centre; the plate does not grow")
  func larger() throws {
    let dot = try #require(IndicatorShape.make(.dot, main: 100, length: 52, size: 52, padding: 10, scale: 1.5))
    #expect(dot.length == 6)
    #expect(dot.main + dot.length / 2 == 126)
    #expect(dot.cross + dot.thickness / 2 == 5)
    let bar = try #require(IndicatorShape.make(.bar, main: 100, length: 52, size: 52, padding: 10, scale: 1.5))
    #expect(bar.length == 24)
    #expect(bar.thickness == 4.5)
    #expect(
      IndicatorShape.make(.plate, main: 100, length: 52, size: 52, padding: 10, scale: 1.5)
        == IndicatorShape.make(.plate, main: 100, length: 52, size: 52, padding: 10))
  }

  @Test("DockFix's switches come along")
  func imported() throws {
    let file = #"{"items": [], "theme": {"distinguishFrontmost": true, "distinguishHidden": true}}"#
    let new = try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings
    #expect(new.marks == DockAppMarks(front: true, hidden: true))
  }
}
