// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// Item spacing and content padding, and the preview delay.
@Suite("Spacing, padding and preview delay")
@MainActor
struct DockSpacingTests {
  @Test("6 and 10 pt by default, as before; the bar's length and thickness follow them")
  func metrics() {
    let settings = DockSettings()
    #expect(settings.metrics().spacing == 6)
    #expect(settings.metrics().padding == 10)
    var wide = settings
    wide.spacing = 12
    wide.padding = 14
    let shapes = Array(repeating: TileShape.app, count: 4)
    let before = Magnification.restLength(shapes: shapes, metrics: settings.metrics())
    let after = Magnification.restLength(shapes: shapes, metrics: wide.metrics())
    #expect(after - before == 3 * 6 + 2 * 4)
    #expect(wide.metrics().thickness == 52 + 28)
  }

  @Test("plates never touch: closer tiles, smaller plates")
  func plates() throws {
    let close = try #require(IndicatorShape.make(.plate, main: 100, length: 52, size: 52, padding: 10, spacing: 2))
    #expect(close.main == 99.5)
    let none = try #require(IndicatorShape.make(.plate, main: 100, length: 52, size: 52, padding: 10, spacing: 0))
    #expect(none.length == 52)
  }

  @Test("out of range reads as the nearest end")
  func saved() throws {
    let wild = try JSONDecoder().decode(
      DockSettings.self, from: Data(#"{"spacing":-3,"padding":90,"previewDelay":9}"#.utf8))
    #expect(wild.spacing == 0)
    #expect(wild.padding == 20)
    #expect(wild.previewDelay == 2)
    #expect(DockSettings().previewDelay == 0.6)
  }
}
