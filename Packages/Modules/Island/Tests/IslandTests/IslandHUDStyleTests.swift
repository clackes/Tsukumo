// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import Testing

@testable import Island

@Suite("Island HUD style")
@MainActor
struct IslandHUDStyleTests {
  private let hud = IslandActivity.hud(kind: .volume, level: 0.5, muted: false)

  @Test("under the notch by default, as before")
  func defaults() {
    #expect(IslandModel().hudStyle == .row)
    #expect(IslandGeometry.presentation(isOpen: false, activity: hud, hasNotch: true) == .hud)
  }

  @Test("inline, the HUD takes the compact shape in the notch line; other activities do not change")
  func inline() {
    #expect(IslandGeometry.presentation(isOpen: false, activity: hud, hasNotch: true, inlineHUD: true) == .compact)
    #expect(
      IslandGeometry.presentation(
        isOpen: false, activity: .charging(percent: 80), hasNotch: true, inlineHUD: true) == .compact)
    #expect(
      IslandGeometry.presentation(isOpen: false, activity: .lock(isLocked: true), hasNotch: true, inlineHUD: true)
        == .lock)
    #expect(IslandGeometry.presentation(isOpen: true, activity: hud, hasNotch: true, inlineHUD: true) == .expanded)
  }

  @Test("the inline HUD is as tall as the notch; the row grows under it")
  func heights() {
    let notch = CGRect(x: 662, y: 950, width: 188, height: 32)
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let compact = IslandGeometry.frame(for: .compact, notch: notch, screenFrame: screen)
    let row = IslandGeometry.frame(for: .hud, notch: notch, screenFrame: screen)
    #expect(compact.height == notch.height)
    #expect(row.height > notch.height)
    #expect(IslandHUDMiniBar.width < IslandGeometry.earWidth)
  }

  @Test("the style is saved by name")
  func codable() throws {
    let data = try JSONEncoder().encode(IslandHUDStyle.inline)
    #expect(String(data: data, encoding: .utf8) == "\"inline\"")
    #expect(try JSONDecoder().decode(IslandHUDStyle.self, from: data) == .inline)
  }
}
