// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Testing

@testable import Island

/// The tap itself is never played in tests: it acts on the trackpad.
@Suite("Island haptic")
@MainActor
struct IslandHapticTests {
  @Test("off by default, as before; a light level-change tap when on")
  func defaults() {
    #expect(IslandModel().opensWithHaptic == false)
    #expect(IslandHaptics.pattern == .levelChange)
  }
}
