// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// DockFix's two-tone bar: the tint runs into a second one along the bar.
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

  @Test("DockFix's second tint comes along only with its two-tone switch on")
  func imported() throws {
    let on = ##"{"items": [], "theme": {"dockTint": "#1E6FD9", "dockTwoTone": true, "dockTintEnd": "#BF5AF2"}}"##
    #expect(try #require(DockFixImport.read(Data(on.utf8), over: DockSettings())).settings.look.tintEnd == "#BF5AF2")
    let off = ##"{"items": [], "theme": {"dockTint": "#1E6FD9", "dockTwoTone": false, "dockTintEnd": "#BF5AF2"}}"##
    #expect(try #require(DockFixImport.read(Data(off.utf8), over: DockSettings())).settings.look.tintEnd == nil)
  }
}
