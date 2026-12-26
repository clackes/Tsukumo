// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// Open apps' mark in DockFix's styles: where each one goes beside a 52 pt icon.
@Suite("Open apps' indicator")
struct DockIndicatorTests {
  private func shape(_ style: DockIndicator, length: Double = 52) -> IndicatorShape? {
    IndicatorShape.make(style, main: 100, length: length, size: length, padding: 10)
  }

  @Test("the dot, the ring and the bar sit centred between the edge and the icon")
  func marks() throws {
    #expect(shape(.dot) == IndicatorShape(main: 124, cross: 3, length: 4, thickness: 4, cornerRadius: 2))
    let ring = try #require(shape(.ring))
    #expect(ring.isOutline)
    #expect(ring.main + ring.length / 2 == 126)
    #expect(ring.cross + ring.thickness / 2 == 5)
    let bar = try #require(shape(.bar))
    #expect(bar.length == 16)
    #expect(bar.main + bar.length / 2 == 126)
    #expect(bar.cross + bar.thickness / 2 == 5)
    #expect(try #require(shape(.bar, length: 70)).length == 21)
    #expect(shape(.none) == nil)
  }

  @Test("the plate is behind the icon, a little larger, and neighbours do not touch")
  func plate() throws {
    let plate = try #require(shape(.plate))
    #expect(plate.isBehind)
    #expect(plate.main == 97.5)
    #expect(plate.cross == 7.5)
    #expect(plate.length == 57)
    #expect(plate.thickness == 57)
    #expect(2 * IndicatorShape.plateMargin < DockSettings().metrics().spacing)
  }

  @Test("the style is part of the look: a dot by default, also for older saves and unknown styles")
  func saved() throws {
    #expect(DockLook().indicator == .dot)
    let old = try JSONDecoder().decode(DockLook.self, from: Data(#"{"style":"clear"}"#.utf8))
    #expect(old.indicator == .dot)
    let unknown = try JSONDecoder().decode(DockLook.self, from: Data(#"{"indicator":"sparkle"}"#.utf8))
    #expect(unknown.indicator == .dot)
    let ring = DockLook(style: .glass, indicator: .ring)
    #expect(try JSONDecoder().decode(DockLook.self, from: JSONEncoder().encode(ring)) == ring)
  }
}
