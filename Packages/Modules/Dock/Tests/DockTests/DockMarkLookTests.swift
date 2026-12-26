// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import Testing

@testable import Dock

/// The open apps' mark's colour, opacity and size, as DockFix's indicator appearance.
@Suite("Open apps' mark look")
@MainActor
struct DockMarkLookTests {
  @Test("the bar's ink at 75% and the usual size by default, also for looks saved before")
  func defaults() throws {
    let look = DockLook()
    #expect(look.markColor == nil)
    #expect(look.markOpacity == 0.75)
    #expect(look.markSize == 1)
    let old = try JSONDecoder().decode(DockLook.self, from: Data(#"{"style":"clear","indicator":"ring"}"#.utf8))
    #expect(old.markColor == nil)
    #expect(old.markOpacity == 0.75)
    #expect(old.markSize == 1)
  }

  @Test("kept in theme files, normalised and within range")
  func saved() throws {
    var look = DockLook()
    look.markColor = "#FF453A"
    look.markOpacity = 0.4
    look.markSize = 1.5
    let file = try #require(DockThemeFile.decode(DockThemeFile(name: "Marks", look: look).encoded()))
    #expect(file.look == look)
    let odd = try JSONDecoder().decode(
      DockLook.self, from: Data(#"{"markColor":"ff453a","markOpacity":0,"markSize":9}"#.utf8))
    #expect(odd.markColor == "#FF453A")
    #expect(odd.markOpacity == DockLook.markOpacityRange.lowerBound)
    #expect(odd.markSize == DockLook.markSizeRange.upperBound)
    let word = try JSONDecoder().decode(DockLook.self, from: Data(#"{"markColor":"red"}"#.utf8))
    #expect(word.markColor == nil)
  }

  @Test("the bar's ink or the mark's own colour, at the mark's opacity; opaque for the app in front")
  func ink() throws {
    let ink = CGColor(gray: 0, alpha: 1)
    var look = DockLook()
    look.markOpacity = 0.55
    #expect(look.markInk(over: ink).alpha == 0.55)
    #expect(look.markInk(over: ink).components?.first == 0)
    #expect(look.markInk(over: ink, front: true).alpha == 1)
    look.markColor = "#FF0000"
    let red = look.markInk(over: ink)
    #expect(red.alpha == 0.55)
    #expect(red.components?.prefix(3).map { $0 } == [1, 0, 0])
  }

  @Test("the size grows the dot, the ring and the bar, never the plate")
  func size() throws {
    let dot = try #require(IndicatorShape.make(.dot, main: 0, length: 48, size: 48, padding: 10, scale: 2))
    #expect(dot.length == 8)
    let plate = try #require(IndicatorShape.make(.plate, main: 0, length: 48, size: 48, padding: 10, scale: 2))
    let usual = try #require(IndicatorShape.make(.plate, main: 0, length: 48, size: 48, padding: 10))
    #expect(plate == usual)
  }

  @Test("DockFix's indicator colour, opacity and scale come along; its \"\" is the automatic colour")
  func imported() throws {
    let custom = ##"""
      {"items": [], "theme": {"indicator": {"style": "ring", "color": "#32d74b", "opacity": 0.4, "scale": 1.5}}}
      """##
    let look = try #require(DockFixImport.read(Data(custom.utf8), over: DockSettings())).settings.look
    #expect(look.indicator == .ring)
    #expect(look.markColor == "#32D74B")
    #expect(look.markOpacity == 0.4)
    #expect(look.markSize == 1.5)

    var coloured = DockSettings()
    coloured.look.markColor = "#FF453A"
    let plain = #"{"items": [], "theme": {"indicator": {"style": "dot", "color": "", "opacity": 0.55, "scale": 1}}}"#
    let other = try #require(DockFixImport.read(Data(plain.utf8), over: coloured)).settings.look
    #expect(other.markColor == nil)
    #expect(other.markOpacity == 0.55)
    #expect(other.markSize == 1)
  }
}
