// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import QuartzCore
import Testing

@testable import Dock

/// DockFix's rolling digits on the badges.
@Suite("Rolling badge digits")
struct BadgeRollTests {
  @Test("a growing count rolls up, a shrinking one down, anything else fades")
  func direction() {
    #expect(BadgeRoll.direction(from: "3", to: "4") == .up)
    #expect(BadgeRoll.direction(from: "12", to: "2") == .down)
    #expect(BadgeRoll.direction(from: "98", to: "99+") == .up)
    #expect(BadgeRoll.direction(from: "!", to: "1") == .fade)
    #expect(BadgeRoll.direction(from: "5", to: "5") == .fade)
  }

  @Test("the transition pushes from below when the count grows")
  func transition() {
    let up = BadgeRoll.transition(from: "1", to: "2")
    #expect(up.type == .push && up.subtype == .fromBottom)
    let down = BadgeRoll.transition(from: "2", to: "1")
    #expect(down.type == .push && down.subtype == .fromTop)
    #expect(BadgeRoll.transition(from: "new", to: "1").type == .fade)
    #expect(up.duration == BadgeRoll.duration)
  }
}
