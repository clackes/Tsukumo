// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// Now Playing in the dock with sound levels in place of the progress.
@Suite("Now Playing levels")
@MainActor
struct DockNowPlayingLevelsTests {
  @Test("the progress by default; the choice is kept and reaches the bar")
  func setting() throws {
    #expect(!DockSettings().nowPlayingLevels)
    var settings = DockSettings()
    settings.nowPlayingLevels = true
    #expect(try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings)).nowPlayingLevels)
    let content = DockBarView.Content(
      settings: settings, tiles: [], metrics: settings.metrics(), launching: [], trashIsFull: false)
    #expect(content.nowPlayingLevels)
    #expect(content.look == settings.look)
    #expect(content.edge == settings.edge)
  }

  @Test("album colours by default; the Glass style reaches the bar")
  func glass() {
    #expect(!DockSettings().nowPlayingGlass)
    var settings = DockSettings()
    settings.nowPlayingGlass = true
    let content = DockBarView.Content(
      settings: settings, tiles: [], metrics: settings.metrics(), launching: [], trashIsFull: false)
    #expect(content.nowPlayingGlass)
  }
}
