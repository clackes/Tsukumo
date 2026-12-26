// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import Testing

@testable import Dock

/// DockFix's own indicators for the front, hidden and minimised apps.
@Suite("Marks for the front, hidden and minimized apps")
struct DockStateMarksTests {
  @Test("left empty, they are as before: larger and opaque, a ring, fainter")
  func defaults() {
    var look = DockLook()
    look.markSize = 1.2
    #expect(look.mark(front: false, hidden: false, minimized: false) == .init(style: .dot, opacity: 0.75, scale: 1.2))
    #expect(look.mark(front: true, hidden: false, minimized: false).opacity == 1)
    #expect(abs(look.mark(front: true, hidden: false, minimized: false).scale - 1.8) < 0.0001)
    #expect(look.mark(front: false, hidden: true, minimized: false).style == .ring)
    #expect(abs(look.mark(front: false, hidden: false, minimized: true).opacity - 0.75 * 0.25 / 0.55) < 0.0001)
    // A hidden app's mark comes before the front app's.
    #expect(look.mark(front: true, hidden: true, minimized: false).style == .ring)
  }

  @Test("their own style, colour, opacity and size")
  func own() throws {
    var look = DockLook()
    look.frontMark = DockStateMark(style: .bar, color: "#ff0000", opacity: 0.5, scale: 2)
    look.hiddenMark = DockStateMark()
    look.indicator = .plate
    let front = look.mark(front: true, hidden: false, minimized: false)
    #expect(front == .init(style: .bar, color: "#FF0000", opacity: 0.5, scale: 2))
    // Empty, the hidden app's mark follows the open apps'.
    #expect(look.mark(front: false, hidden: true, minimized: false).style == .plate)
    let ink = look.ink(front, over: CGColor(gray: 1, alpha: 1))
    #expect(ink.alpha == 0.5)
    #expect(try #require(ink.components).first == 1)
  }

  @Test("saved with the look; older looks keep the ring for hidden apps")
  func coding() throws {
    var look = DockLook()
    look.minimizedMark = DockStateMark(style: .ring, opacity: 0.3)
    let data = try JSONEncoder().encode(look)
    #expect(try JSONDecoder().decode(DockLook.self, from: data) == look)
    let old = try JSONDecoder().decode(DockLook.self, from: Data("{}".utf8))
    #expect(old.hiddenMark == .hiddenDefault && old.frontMark == DockStateMark())
  }

  @Test("DockFix's three indicators come along")
  func imported() throws {
    let file = #"""
      {"items": [], "theme": {
        "frontmostIndicator": {"color": "", "opacity": 1, "scale": 1.5, "style": "dot"},
        "hiddenIndicator": {"color": "", "opacity": 0.55, "scale": 1, "style": "ring"},
        "minimizedIndicator": {"color": "#00FF00", "opacity": 0.25, "scale": 1, "style": "bar"}}}
      """#
    let look = try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings.look
    #expect(look.frontMark == DockStateMark(style: .dot, opacity: 1, scale: 1.5))
    #expect(look.hiddenMark == DockStateMark(style: .ring, opacity: 0.55, scale: 1))
    #expect(look.minimizedMark == DockStateMark(style: .bar, color: "#00FF00", opacity: 0.25, scale: 1))
  }
}
