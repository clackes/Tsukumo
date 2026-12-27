// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import Testing

@testable import Dock

/// Now Playing "scroll" and "progress" options in the Dock.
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

  @Test("progress and scroll reach the bar")
  func reachTheBar() {
    var settings = DockSettings()
    settings.nowPlayingProgress = false
    settings.nowPlayingScrolls = false
    let content = DockBarView.Content(
      settings: settings, tiles: [], metrics: settings.metrics(), launching: [], trashIsFull: false)
    #expect(!content.nowPlayingScrolls)
    #expect(!content.nowPlayingProgress)
    var other = content
    other.nowPlayingScrolls = true
    #expect(other.needsNewLayers(after: content))
  }
}
