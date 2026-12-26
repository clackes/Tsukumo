// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import ModuleKit
import Testing

@Suite("Don't open while typing")
struct TypingGuardTests {
  @Test("a recent key holds the hover back for the rest of the pause")
  func recentKey() {
    #expect(TypingGuard.wait(sinceLastKey: 0.3, pause: 0.8) == 0.5)
    #expect(TypingGuard.wait(sinceLastKey: 0, pause: 0.8) == 0.8)
  }

  @Test("keys still long enough, or never pressed, let it open")
  func stillKeys() {
    #expect(TypingGuard.wait(sinceLastKey: 0.8, pause: 0.8) == nil)
    #expect(TypingGuard.wait(sinceLastKey: 5000, pause: 0.8) == nil)
    #expect(TypingGuard.wait(sinceLastKey: .infinity, pause: 0.8) == nil)
  }

  @Test("a clock that went backwards never waits longer than the pause")
  func negative() {
    #expect(TypingGuard.wait(sinceLastKey: -2, pause: 0.8) == 0.8)
  }
}
