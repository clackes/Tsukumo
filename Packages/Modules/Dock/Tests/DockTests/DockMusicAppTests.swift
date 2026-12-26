// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import Testing

@testable import Dock

/// DockFix's "preferred music app" in the Dock's settings.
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

  @Test("DockFix's choice comes along, and reaches the widgets")
  func imported() throws {
    let json = #"{"items": [], "behavior": {"preferredMusicApp": "music"}}"#
    let result = try #require(DockFixImport.read(Data(json.utf8), over: DockSettings()))
    #expect(result.settings.musicApp == .music)
    let content = DockBarView.Content(
      settings: result.settings, tiles: [], metrics: result.settings.metrics(), launching: [], trashIsFull: false)
    #expect(content.musicApp == .music)
  }
}
