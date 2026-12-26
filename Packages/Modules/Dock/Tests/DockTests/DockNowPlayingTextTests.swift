// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import Testing

@testable import Dock

/// DockFix's Now Playing "scroll" and "progress" options in the Dock.
@Suite("Now Playing's titles and progress (Dock)")
struct DockNowPlayingTextTests {
  @Test("both on by default; saved choices are kept")
  func saved() throws {
    #expect(DockSettings().nowPlayingScrolls)
    #expect(DockSettings().nowPlayingProgress)
    var settings = DockSettings()
    settings.nowPlayingScrolls = false
    settings.nowPlayingProgress = false
    let decoded = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(!decoded.nowPlayingScrolls)
    #expect(!decoded.nowPlayingProgress)
  }

  @Test("DockFix's Now Playing brings levels, progress and scroll, and they reach the bar")
  func imported() throws {
    let json = #"""
      {"items": [{"id": "n", "kind": "nowPlaying", "config": {"levels": "true", "progress": "false",
        "scroll": "false"}}]}
      """#
    let result = try #require(DockFixImport.read(Data(json.utf8), over: DockSettings()))
    #expect(result.settings.nowPlayingLevels)
    #expect(!result.settings.nowPlayingProgress)
    #expect(!result.settings.nowPlayingScrolls)
    let content = DockBarView.Content(
      settings: result.settings, tiles: [], metrics: result.settings.metrics(), launching: [], trashIsFull: false)
    #expect(!content.nowPlayingScrolls)
    #expect(!content.nowPlayingProgress)
    var other = content
    other.nowPlayingScrolls = true
    #expect(other.needsNewLayers(after: content))
  }
}
