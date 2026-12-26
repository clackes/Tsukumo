// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// Badges as DockFix's: a count that stops at a cap, or a dot; and from DockFix's file.
@Suite("Badges")
@MainActor
struct DockBadgeTests {
  @Test("a count over the cap shows the cap and a plus; other labels stay; a dot has no text")
  func text() {
    let look = DockBadgeLook()
    #expect(look.text("3") == "3")
    #expect(look.text("99") == "99")
    #expect(look.text("120") == "99+")
    #expect(look.text("!") == "!")
    #expect(DockBadgeLook(cap: .nine).text("12") == "9+")
    #expect(DockBadgeLook(cap: .nineHundred).text("1000") == "999+")
    #expect(DockBadgeLook(cap: .unlimited).text("1234") == "1234")
    #expect(DockBadgeLook(style: .dot).text("5") == "")
  }

  @Test("counts up to 99 with an outline by default; older saves keep that")
  func defaults() throws {
    let old = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"showsBadges":true}"#.utf8))
    #expect(old.badges == DockBadgeLook(style: .count, cap: .ninetyNine, border: true))
    let unknown = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"badgeStyle":"star","badgeCap":"x"}"#.utf8))
    #expect(unknown.badges == DockBadgeLook())
  }

  @Test("a badge grows when its count does, or when it appears; not when it shrinks or goes")
  func increases() {
    let old = ["mail": "3", "notes": "!", "music": "2"]
    let new = ["mail": "5", "notes": "!", "music": "1", "slack": "1", "chat": "!"]
    #expect(DockBadgeLook.increases(from: old, to: new) == ["mail", "slack", "chat"])
    #expect(DockBadgeLook.increases(from: new, to: [:]).isEmpty)
    #expect(DockSettings().badgeBounces)
  }

  @Test("no jump for the first reading, nor for badges coming back after an empty one")
  func watch() {
    var watch = BadgeWatch()
    #expect(watch.read(["mail": "2", "chat": "1"]).isEmpty)
    #expect(watch.read(["mail": "3", "chat": "1"]) == ["mail"])
    #expect(watch.read([:]).isEmpty)
    #expect(watch.read(["mail": "3", "chat": "1"]).isEmpty)
    #expect(watch.read(["mail": "3", "chat": "1", "notes": "1"]) == ["notes"])
    watch.reset()
    #expect(watch.read(["mail": "9"]).isEmpty)
  }

  @Test("an app's own badge: a dot or a count of its own, or none at all")
  func perApp() throws {
    var settings = DockSettings()
    settings.badgeOverrides = ["mail": .dot, "chat": .off, "notes": .count]
    settings.badgeStyle = .dot
    let look = settings.badges
    #expect(look.style(for: "mail") == .dot)
    #expect(look.style(for: "notes") == .count)
    #expect(look.style(for: "music") == .dot)
    #expect(look.text("5", bundleID: "notes") == "5")
    #expect(look.text("5", bundleID: "music") == "")
    let shown = DockBadgeLook.shown(["mail": "1", "chat": "2", "music": "3"], overrides: settings.badgeOverrides)
    #expect(shown == ["mail": "1", "music": "3"])
    let back = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(back.badgeOverrides == settings.badgeOverrides)
  }

  @Test("the corner: top right by default, top left on a dock at the right edge, or as chosen")
  func corner() {
    let badge = CGSize(width: 20, height: 20)
    let icon = CGSize(width: 52, height: 52)
    #expect(
      DockBadgeCorner.automatic.frame(of: badge, on: icon, edge: .bottom) == CGRect(x: 36, y: 35, width: 20, height: 20)
    )
    #expect(DockBadgeCorner.automatic.frame(of: badge, on: icon, edge: .right).minX == -4)
    #expect(
      DockBadgeCorner.bottomLeading.frame(of: badge, on: icon, edge: .bottom)
        == CGRect(x: -4, y: -3, width: 20, height: 20))
    #expect(DockBadgeCorner.bottomTrailing.frame(of: badge, on: icon, edge: .left).minY == -3)
  }

  @Test("size and colour: Apple's by default; out of range and odd colours read as the nearest or none")
  func sizeAndColour() throws {
    #expect(DockSettings().badges.scale == 1)
    #expect(DockSettings().badges.cgColor == DockBadgeLook.systemRed)
    let wild = try JSONDecoder().decode(
      DockSettings.self, from: Data(#"{"badgeScale":9,"badgeColor":"blue","badgeCorner":"middle"}"#.utf8))
    #expect(wild.badgeScale == DockSettings.badgeScaleRange.upperBound)
    #expect(wild.badgeColor == nil)
    #expect(wild.badgeCorner == .automatic)
    let file = #"""
      {"items": [], "theme": {"badge": {"style": "count", "corner": "bottomLeading", "scale": 1.2, "tint": "custom",
       "color": "#0a84ff"}}}
      """#
    let new = try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings
    #expect(new.badgeCorner == .bottomLeading)
    #expect(new.badgeScale == 1.2)
    #expect(new.badgeColor == "#0A84FF")
  }

  @Test("DockFix's badge comes along: off turns badges off, a dot or a count turns them on")
  func imported() throws {
    let dot = #"""
      {"items": [], "theme": {"badge": {"style": "dot", "cap": "nine", "border": false, "bounceOnIncrease": false}}}
      """#
    var off = DockSettings()
    off.showsBadges = false
    let new = try #require(DockFixImport.read(Data(dot.utf8), over: off)).settings
    #expect(new.showsBadges)
    #expect(new.badges == DockBadgeLook(style: .dot, cap: .nine, border: false))
    #expect(!new.badgeBounces)
    let none = #"{"items": [], "theme": {"badge": {"style": "off"}}}"#
    #expect(try #require(DockFixImport.read(Data(none.utf8), over: DockSettings())).settings.showsBadges == false)
  }
}
