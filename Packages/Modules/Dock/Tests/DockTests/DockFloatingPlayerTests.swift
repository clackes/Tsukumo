// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import DesignSystem
import Foundation
import Testing

@testable import Dock

/// DockFix's floating player: where it goes, what is kept, what comes from DockFix.
@Suite("Floating player")
struct DockFloatingPlayerTests {
  private let main = CGRect(x: 0, y: 0, width: 1440, height: 875)
  private let side = CGRect(x: 1440, y: 0, width: 1920, height: 1055)
  private let pill = NowPlayingFloatingLayout.pill.size

  @Test("never moved: the main screen's top right corner, inside its margin")
  func firstPlace() {
    let frame = DockFloatingPlacement.frame(size: pill, saved: nil, screens: [main, side], fallback: main)
    #expect(frame == CGRect(x: 1440 - 320 - 20, y: 875 - 64 - 20, width: 320, height: 64))
  }

  @Test("where it was left, on any screen")
  func savedPlace() {
    let left = CGPoint(x: 1600, y: 300)
    let frame = DockFloatingPlacement.frame(size: pill, saved: left, screens: [main, side], fallback: main)
    #expect(frame.origin == left)
  }

  @Test("partly off its screen, it is moved back inside")
  func keptInside() {
    let frame = DockFloatingPlacement.frame(
      size: pill, saved: CGPoint(x: 1300, y: 860), screens: [main], fallback: main)
    #expect(frame.origin == CGPoint(x: 1440 - 320, y: 875 - 64))
  }

  @Test("its screen gone, the main screen's corner again")
  func screenGone() {
    let frame = DockFloatingPlacement.frame(
      size: pill, saved: CGPoint(x: 2000, y: 400), screens: [main], fallback: main)
    #expect(frame.origin == CGPoint(x: 1100, y: 791))
  }

  @Test("a pill, closed, in older saves; kept across profiles")
  func saved() throws {
    let old = try JSONDecoder().decode(DockSettings.self, from: Data("{}".utf8))
    #expect(old.floatingPlayer == DockFloatingPlayerSettings())
    #expect(old.floatingPlayer.layout == .pill)
    #expect(!old.floatingPlayer.isOpen)
    var settings = DockSettings()
    settings.floatingPlayer.layout = .card
    settings.floatingPlayer.isOpen = true
    let decoded = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(decoded.floatingPlayer == settings.floatingPlayer)
    let newer = Data(#"{"floatingPlayer": {"layout": "bubble", "isOpen": true}}"#.utf8)
    let fromNewer = try JSONDecoder().decode(DockSettings.self, from: newer)
    #expect(fromNewer.floatingPlayer.layout == .pill)
    #expect(fromNewer.floatingPlayer.isOpen)
    #expect(DockProfiles.settings(loading: DockSettings(), over: settings).floatingPlayer == settings.floatingPlayer)
  }

  @Test("DockFix's shape comes along; it is not opened by it")
  func imported() throws {
    let json = #"{"items": [], "behavior": {"floatingPlayerLayout": "card"}}"#
    let result = try #require(DockFixImport.read(Data(json.utf8), over: DockSettings()))
    #expect(result.settings.floatingPlayer.layout == .card)
    #expect(!result.settings.floatingPlayer.isOpen)
    let unknown = #"{"items": [], "behavior": {"floatingPlayerLayout": "orb"}}"#
    let kept = try #require(DockFixImport.read(Data(unknown.utf8), over: DockSettings()))
    #expect(kept.settings.floatingPlayer.layout == .pill)
  }
}
