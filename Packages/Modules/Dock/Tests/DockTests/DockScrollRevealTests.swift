// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// DockFix's "Scroll up to reveal windows": once per gesture, upward only.
@Suite("Scroll up to show windows")
@MainActor
struct DockScrollRevealTests {
  private func event(_ upward: Double, _ phase: ScrollReveal.Phase, at time: TimeInterval) -> ScrollReveal.Event {
    ScrollReveal.Event(upward: upward, phase: phase, time: time)
  }

  /// Whether each event, fed in turn, shows the windows.
  private func shows(_ events: [ScrollReveal.Event]) -> [Bool] {
    var reveal = ScrollReveal()
    return events.map { reveal.feed($0) }
  }

  @Test("a trackpad gesture shows the windows once it has gone far enough up, and only once")
  func trackpad() {
    let events = [
      event(3, .began, at: 0), event(3, .changed, at: 0.02), event(3, .changed, at: 0.04),
      event(30, .changed, at: 0.06), event(0, .ended, at: 0.08), event(40, .momentum, at: 0.1),
      event(2, .began, at: 1), event(7, .changed, at: 1.02),
    ]
    #expect(shows(events) == [false, false, true, false, false, false, false, true])
  }

  @Test("down, or up and back down, shows nothing; momentum never counts")
  func downward() {
    let events = [
      event(-20, .began, at: 0), event(-20, .changed, at: 0.02), event(5, .changed, at: 0.04),
      event(-5, .changed, at: 0.06), event(0, .ended, at: 0.08), event(100, .momentum, at: 0.1),
    ]
    #expect(!shows(events).contains(true))
  }

  @Test("a wheel's notches count as one gesture until a pause")
  func wheel() {
    let events = [
      event(10, .wheel, at: 0), event(10, .wheel, at: 0.1), event(10, .wheel, at: 0.2),
      event(10, .wheel, at: 0.2 + ScrollReveal.pause + 0.05), event(-10, .wheel, at: 2),
    ]
    #expect(shows(events) == [true, false, false, true, false])
  }

  @Test("off by default, kept, and DockFix's switch comes along")
  func setting() throws {
    #expect(!DockSettings().scrollShowsWindows)
    var settings = DockSettings()
    settings.scrollShowsWindows = true
    #expect(try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings)).scrollShowsWindows)
    let file = #"{"items": [], "behavior": {"scrollToRevealWindows": true}}"#
    #expect(try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings.scrollShowsWindows)
  }
}
