// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import Testing

@testable import Dock

/// "preferred music app" in the Dock's settings.
@Suite("Music app when nothing plays (Dock)")
struct DockMusicAppTests {
  @Test("Automatic by default; a saved choice is kept, an unknown one reads as missing")
  func decoding() throws {
    #expect(DockSettings().musicApp == .automatic)
    var settings = DockSettings()
    settings.musicApp = .spotify
    let data = try JSONEncoder().encode(settings)
    #expect(try JSONDecoder().decode(DockSettings.self, from: data).musicApp == .spotify)
    let unknown = Data(#"{"musicApp": "tidal"}"#.utf8)
    #expect(try JSONDecoder().decode(DockSettings.self, from: unknown).musicApp == .automatic)
  }

  @Test("the choice reaches the widgets")
  func reachesTheBar() {
    var settings = DockSettings()
    settings.musicApp = .music
    let content = DockBarView.Content(
      settings: settings, tiles: [], metrics: settings.metrics(), launching: [], trashIsFull: false)
    #expect(content.musicApp == .music)
  }
}
