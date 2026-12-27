// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// Two-tone bar: the tint runs into a second one along the bar.
@Suite("Two-tone bar")
@MainActor
struct DockTwoToneTests {
  @Test("one colour by default; the second tint is kept, normalised, in the look and its theme files")
  func saved() throws {
    #expect(DockLook().tintEnd == nil)
    let look = try JSONDecoder().decode(DockLook.self, from: Data(##"{"tint":"#1e6fd9","tintEnd":"bf5af2"}"##.utf8))
    #expect(look.tintEnd == "#BF5AF2")
    let odd = try JSONDecoder().decode(DockLook.self, from: Data(#"{"tintEnd":"purple"}"#.utf8))
    #expect(odd.tintEnd == nil)
  }

  @Test("along the bar: left to right at the bottom, top to bottom on a side")
  func direction() {
    #expect(DockLook.gradientEnds(edge: .bottom) == (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)))
    #expect(DockLook.gradientEnds(edge: .left).start.y == 1)
    #expect(DockLook.gradientEnds(edge: .right).end.y == 0)
  }
}
