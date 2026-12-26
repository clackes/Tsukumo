// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Testing

@testable import Dock

/// DockFix's 3D Shelf: a floor under the icons in place of the panel.
@Suite("3D Shelf")
@MainActor
struct DockShelfTests {
  private let bar = CGRect(x: 20, y: 0, width: 400, height: 72)

  @Test("the floor is twice the padding deep, shorter at the back, and the icons' feet stay on it")
  func shape() {
    for padding in [4.0, 10, 20] {
      let shape = DockShelfShape(bar: bar, padding: padding, corners: 0)
      #expect(shape.frame == CGRect(x: 20, y: 0, width: 400, height: 2 * padding))
      let path = shape.path
      #expect(path.contains(CGPoint(x: 1, y: 0.1)))
      #expect(!path.contains(CGPoint(x: 1, y: 2 * padding - 0.1)))
      // The first and last icon stand `padding` from the ends and from the edge.
      #expect(path.contains(CGPoint(x: padding, y: padding)))
      #expect(path.contains(CGPoint(x: 400 - padding, y: padding)))
    }
  }

  @Test("rounded corners stay inside the floor, and a very short bar keeps a back")
  func corners() {
    let shape = DockShelfShape(bar: bar, padding: 10, corners: 40)
    #expect(shape.cornerRadius == 4)
    #expect(CGRect(x: 0, y: 0, width: 400, height: 20).insetBy(dx: -0.01, dy: -0.01).contains(shape.path.boundingBox))
    let short = DockShelfShape(bar: CGRect(x: 0, y: 0, width: 24, height: 72), padding: 20, corners: 0)
    #expect(short.inset == 6)
  }

  @Test("only at the bottom: on a side edge the shelf is the plain glass")
  func edges() {
    let look = DockLook(style: .shelf)
    #expect(look.drawnStyle(on: .bottom) == .shelf)
    #expect(look.drawnStyle(on: .left) == .glass)
    #expect(look.drawnStyle(on: .right) == .glass)
    #expect(DockLook(style: .solid).drawnStyle(on: .left) == .solid)
  }

  @Test("clear white without a tint; two tints run from the front to the back; the ink stays readable")
  func colours() throws {
    let plain = DockLook(style: .shelf, opacity: 0.5)
    #expect(plain.shelfColors.front.components == [1, 1, 1, 0.35])
    #expect(plain.shelfColors.back.alpha < plain.shelfColors.front.alpha)
    let two = DockLook(style: .shelf, tint: "#FF0000", tintEnd: "#0000FF")
    #expect(try #require(two.shelfColors.front.components).prefix(3) == [1, 0, 0])
    #expect(try #require(two.shelfColors.back.components).prefix(3) == [0, 0, 1])
    #expect(plain.ownInk(on: .bottom)?.components?.first == 0)
    #expect(plain.ownInk(on: .left) == nil)
    #expect(DockLook(style: .shelf, tint: "#2B2B2E").ownInk(on: .bottom)?.components?.first == 1)
    #expect(DockLook(style: .solid).ownInk(on: .bottom) == nil)
  }

  @Test("the bar draws the floor in place of the panel, and the panel again afterwards")
  func drawing() {
    let view = DockBarView(frame: CGRect(x: 0, y: 0, width: 440, height: 160))
    view.content.look = DockLook(style: .shelf)
    #expect(view.shelf != nil && view.glass.isHidden && view.plate.isHidden)
    #expect(view.shelf?.layer.frame.height == 20)
    view.content.edge = .left
    #expect(view.shelf == nil && !view.glass.isHidden && !view.plate.isHidden)
    view.content.edge = .bottom
    #expect(view.shelf != nil && view.glass.isHidden)
    view.content.look = DockLook(style: .solid, tint: "#2B2B2E")
    #expect(view.shelf == nil && view.glass.isHidden && !view.plate.isHidden)
    #expect(view.plate.backgroundColor != nil)
  }

  @Test("saved with the look, and brought by DockFix's Classic 3D")
  func saved() throws {
    let look = DockLook(style: .shelf)
    #expect(try JSONDecoder().decode(DockLook.self, from: JSONEncoder().encode(look)) == look)
    let file = Data(#"{"items": [], "theme": {"dockMaterial": "classic3D"}}"#.utf8)
    #expect(try #require(DockFixImport.read(file, over: DockSettings())).settings.look.style == .shelf)
  }
}
