// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import Testing

@testable import Dock

/// The clock options in the Dock's settings.
@Suite("Dock clock options (Dock)")
struct DockBarClockTests {
  @Test("the clock's options reach the bar")
  func reachTheBar() {
    var settings = DockSettings()
    settings.clockStyle.face = .dotMatrix
    settings.clockStyle.seconds = true
    settings.clockStyle.textSize = .large
    settings.clockStyle.dateStyle = .full
    let content = DockBarView.Content(
      settings: settings, tiles: [], metrics: settings.metrics(), launching: [], trashIsFull: false)
    #expect(content.clockStyle == settings.clockStyle)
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
