// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import ModuleKit
import Testing

@testable import Tools

@MainActor
@Suite("Tools: Dock clicks")
struct DockClicksTests {
  private let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)

  @Test("only clicks near the bottom, left or right edge are looked at")
  func edges() {
    #expect(DockClicks.isNearDockEdge(CGPoint(x: 800, y: 30), screen: screen))
    #expect(DockClicks.isNearDockEdge(CGPoint(x: 20, y: 600), screen: screen))
    #expect(DockClicks.isNearDockEdge(CGPoint(x: 1690, y: 600), screen: screen))
    #expect(!DockClicks.isNearDockEdge(CGPoint(x: 800, y: 600), screen: screen))
    #expect(!DockClicks.isNearDockEdge(CGPoint(x: 800, y: 1100), screen: screen))
    #expect(!DockClicks.isNearDockEdge(CGPoint(x: 2000, y: 30), screen: screen))
  }

  @Test("a plain click on the icon of the app in front with windows hides it; nothing else does")
  func decision() {
    let safari = URL(fileURLWithPath: "/Applications/Safari.app")
    let notes = URL(fileURLWithPath: "/System/Applications/Notes.app")
    #expect(DockClicks.shouldHide(clicked: safari, frontmost: safari, moved: 0, hasWindows: true))
    #expect(!DockClicks.shouldHide(clicked: safari, frontmost: notes, moved: 0, hasWindows: true))
    #expect(!DockClicks.shouldHide(clicked: safari, frontmost: safari, moved: 12, hasWindows: true))
    #expect(!DockClicks.shouldHide(clicked: safari, frontmost: safari, moved: 0, hasWindows: false))
    #expect(!DockClicks.shouldHide(clicked: safari, frontmost: nil, moved: 0, hasWindows: true))
  }

  @Test("off by default: nothing is monitored until it is turned on, and turning off removes it")
  func monitors() {
    let bag = ResourceBag()
    let clicks = DockClicks(resources: bag)
    #expect(bag.isEmpty)
    #expect(!clicks.isOn)
    var saved: [Bool] = []
    clicks.onChange = { saved.append($0) }
    clicks.setOn(true)
    #expect(clicks.status != .off)
    clicks.setOn(false)
    #expect(bag.isEmpty)
    #expect(saved == [true, false])
    bag.close()
  }
}
