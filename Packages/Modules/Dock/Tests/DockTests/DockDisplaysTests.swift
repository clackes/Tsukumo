// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import Testing

@testable import Dock

/// DockFix's "Display": the screen the dock is on.
@Suite("The dock's screen")
struct DockDisplaysTests {
  private let main = DockScreen(id: 1, uuid: "A", name: "Built-in", frame: CGRect(x: 0, y: 0, width: 1440, height: 900))
  private let side = DockScreen(
    id: 2, uuid: "B", name: "Studio", frame: CGRect(x: 1440, y: -180, width: 2560, height: 1440))

  @Test("the screen with the menu bar by default, wherever the dock was")
  func primary() {
    let screens = [main, side]
    #expect(DockDisplays.choose(.primary, chosen: nil, current: 2, screens: screens) == main)
    #expect(!DockDisplays.follows(.primary, chosen: nil, screens: screens))
    #expect(DockDisplays.choose(.primary, chosen: nil, current: nil, screens: []) == nil)
  }

  @Test("following the pointer it stays where it was, back to the menu bar's screen when that is gone")
  func pointer() {
    #expect(DockDisplays.choose(.pointer, chosen: nil, current: 2, screens: [main, side]) == side)
    #expect(DockDisplays.choose(.pointer, chosen: nil, current: 2, screens: [main]) == main)
    #expect(DockDisplays.follows(.pointer, chosen: nil, screens: [main, side]))
    #expect(!DockDisplays.follows(.pointer, chosen: nil, screens: [main]))
  }

  @Test("a chosen screen, and the pointer's while it is not connected")
  func specific() {
    #expect(DockDisplays.choose(.specific, chosen: "B", current: 1, screens: [main, side]) == side)
    #expect(!DockDisplays.follows(.specific, chosen: "B", screens: [main, side]))
    let third = DockScreen(id: 3, uuid: "C", name: "TV", frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080))
    #expect(DockDisplays.choose(.specific, chosen: "B", current: 3, screens: [main, third]) == third)
    #expect(DockDisplays.follows(.specific, chosen: "B", screens: [main, third]))
  }

  @Test("the built-in screen wherever the menu bar is, and the pointer's while the lid is closed")
  func builtIn() {
    var own = main
    own.isBuiltIn = true
    let third = DockScreen(id: 3, uuid: "C", name: "TV", frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080))
    #expect(DockDisplays.choose(.builtIn, chosen: nil, current: 2, screens: [side, own]) == own)
    #expect(!DockDisplays.follows(.builtIn, chosen: nil, screens: [side, own]))
    #expect(DockDisplays.choose(.builtIn, chosen: nil, current: 3, screens: [side, third]) == third)
    #expect(DockDisplays.choose(.builtIn, chosen: nil, current: 1, screens: [side, third]) == side)
    #expect(DockDisplays.follows(.builtIn, chosen: nil, screens: [side, third]))
    #expect(!DockDisplays.follows(.builtIn, chosen: nil, screens: [side]))
  }

  @Test("a thin band along the dock's edge of every other screen")
  func bands() throws {
    let bottom = DockDisplays.bands(edge: .bottom, current: 1, screens: [main, side])
    #expect(bottom.count == 1)
    let band = try #require(bottom.first)
    #expect(band.0 == 2)
    #expect(band.1 == CGRect(x: 1440, y: -180, width: 2560, height: 2))
    let right = try #require(DockDisplays.bands(edge: .right, current: 2, screens: [main, side]).first)
    #expect(right.0 == 1)
    #expect(right.1 == CGRect(x: 1438, y: 0, width: 2, height: 900))
    let left = try #require(DockDisplays.bands(edge: .left, current: 1, screens: [main, side]).first)
    #expect(left.1 == CGRect(x: 1440, y: -180, width: 2, height: 1440))
  }

  @Test("the picker's tags, a screen keeping its name while away")
  func tags() {
    let screens = [main, side]
    let chosen = DockDisplays.choice(forTag: DockDisplays.tag(forScreen: "B"), screens: screens, previous: .init())
    #expect(chosen == DockDisplayChoice(display: .specific, uuid: "B", name: "Studio"))
    #expect(DockDisplays.tag(for: chosen) == "screen:B")
    let away = DockDisplays.choice(forTag: "screen:B", screens: [main], previous: chosen)
    #expect(away.name == "Studio")
    #expect(DockDisplays.choice(forTag: "pointer", screens: screens, previous: chosen).display == .pointer)
    let builtIn = DockDisplays.choice(forTag: DockDisplays.builtInTag, screens: screens, previous: chosen)
    #expect(builtIn == DockDisplayChoice(display: .builtIn))
    #expect(DockDisplays.tag(for: builtIn) == DockDisplays.builtInTag)
    #expect(DockDisplays.choice(forTag: "primary", screens: screens, previous: chosen) == DockDisplayChoice())
  }

  @Test("saved, kept across profiles, and DockFix's choice comes along")
  func saved() throws {
    let old = try JSONDecoder().decode(DockSettings.self, from: Data("{}".utf8))
    #expect(old.screen == DockDisplayChoice())
    var settings = DockSettings()
    settings.screen = DockDisplayChoice(display: .specific, uuid: "B", name: "Studio")
    let decoded = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(decoded.screen == settings.screen)
    settings.screen = DockDisplayChoice(display: .builtIn)
    let builtIn = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(builtIn.screen.display == .builtIn)
    #expect(DockProfiles.settings(loading: DockSettings(), over: settings).screen == settings.screen)
    let json = #"{"items": [], "behavior": {"displayMode": "pointer"}}"#
    let result = try #require(DockFixImport.read(Data(json.utf8), over: DockSettings()))
    #expect(result.settings.screen.display == .pointer)
  }
}
