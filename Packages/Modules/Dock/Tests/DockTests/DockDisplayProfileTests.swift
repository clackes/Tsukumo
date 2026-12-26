// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// DockFix's display rule: a profile for when an external display is connected.
@Suite("Dock display profile")
struct DockDisplayProfileTests {
  private let items: [DockItem] = [.app("com.apple.finder"), .trash]

  private struct Fixture {
    var profiles: DockProfiles
    let main: UUID
    let desk: UUID
  }

  /// "Main" (in use) and "Desk", with Desk for an external display.
  private func fixture() -> Fixture {
    var profiles = DockProfiles()
    let desk = profiles.add(name: "Desk", items: items, settings: DockSettings())
    let main = profiles.list[0].id
    profiles.active = main
    profiles.withDisplay = desk.id
    return Fixture(profiles: profiles, main: main, desk: desk.id)
  }

  @Test("a display comes: the desk profile, once; it goes: back to the dock it replaced")
  func connectAndDisconnect() {
    let fixture = fixture()
    var profiles = fixture.profiles
    let (main, desk) = (fixture.main, fixture.desk)
    #expect(profiles.profile(forDisplays: true) == desk)
    #expect(profiles.beforeDisplay == main)
    profiles.active = desk
    // Another change while connected (a second display, a resolution): stay.
    #expect(profiles.profile(forDisplays: true) == nil)
    #expect(profiles.profile(forDisplays: false) == main)
    #expect(profiles.beforeDisplay == nil)
    profiles.active = main
    #expect(profiles.profile(forDisplays: false) == nil)
  }

  @Test("no rule, or the desk profile already in use: nothing changes")
  func quiet() {
    let fixture = fixture()
    var profiles = fixture.profiles
    profiles.active = fixture.desk
    #expect(profiles.profile(forDisplays: true) == nil)
    #expect(profiles.beforeDisplay == nil)
    profiles.withDisplay = nil
    #expect(profiles.profile(forDisplays: true) == nil)
  }

  @Test("a profile chosen by hand while connected is left alone; the way back still works")
  func manualChoice() {
    let fixture = fixture()
    var profiles = fixture.profiles
    let main = fixture.main
    let play = profiles.add(name: "Play", items: items, settings: DockSettings())
    profiles.active = main
    _ = profiles.profile(forDisplays: true)
    profiles.active = play.id
    #expect(profiles.profile(forDisplays: true) == nil)
    #expect(profiles.profile(forDisplays: false) == main)
  }

  @Test("removing a profile drops it from the rule; saved ids that are gone read as none")
  func removingAndDecoding() throws {
    let fixture = fixture()
    var profiles = fixture.profiles
    let (main, desk) = (fixture.main, fixture.desk)
    profiles.beforeDisplay = main
    let data = try JSONEncoder().encode(profiles)
    let decoded = try JSONDecoder().decode(DockProfiles.self, from: data)
    #expect(decoded.withDisplay == desk && decoded.beforeDisplay == main)
    profiles.remove(desk)
    #expect(profiles.withDisplay == nil)
    let stray = Data(#"{"list":[],"withDisplay":"7C9E7E3B-0000-4000-8000-000000000000"}"#.utf8)
    #expect(try JSONDecoder().decode(DockProfiles.self, from: stray).withDisplay == nil)
  }
}
