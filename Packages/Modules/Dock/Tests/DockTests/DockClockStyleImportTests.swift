// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import Testing

@testable import Dock

/// DockFix's clock options in the Dock's settings and its import.
@Suite("Dock clock options (Dock)")
struct DockClockStyleImportTests {
  @Test("DockFix's clock item brings its face, seconds, colon, zero and size")
  func imported() throws {
    let json = #"""
      {"items": [{"id": "c", "kind": "clock", "config": {"blinkColon": "true", "face": "dotMatrix",
        "leadingZero": "false", "seconds": "true", "style": "digital", "textSize": "large", "dateStyle": "full"}}]}
      """#
    let result = try #require(DockFixImport.read(Data(json.utf8), over: DockSettings()))
    let style = result.settings.clockStyle
    #expect(style.face == .dotMatrix)
    #expect(style.seconds)
    #expect(style.blinkColon)
    #expect(!style.leadingZero)
    #expect(style.textSize == .large)
    #expect(style.dateStyle == .full)
    #expect(DockFixImport.clockStyle([:]).dateStyle == .weekdayDay)
    #expect(DockFixImport.clockStyle(["face": "word"]).face == .digital)
    let content = DockBarView.Content(
      settings: result.settings, tiles: [], metrics: result.settings.metrics(), launching: [], trashIsFull: false)
    #expect(content.clockStyle == style)
  }

  @Test("the default clock; a saved style is kept")
  func saved() throws {
    #expect(DockSettings().clockStyle == DockClockStyle())
    var settings = DockSettings()
    settings.clockStyle.seconds = true
    let data = try JSONEncoder().encode(settings)
    #expect(try JSONDecoder().decode(DockSettings.self, from: data).clockStyle.seconds)
  }
}
