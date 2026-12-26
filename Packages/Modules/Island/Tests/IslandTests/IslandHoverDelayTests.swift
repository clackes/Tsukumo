// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Testing

@testable import Island

/// NotchNook's open delay, a delay before closing once the pointer has left, and its
/// idle timeout for paused music.
@Suite("Island hover delays")
struct IslandHoverDelayTests {
  @Test("none by default, as before")
  @MainActor
  func defaults() {
    let model = IslandModel()
    #expect(model.openDelay == 0)
    #expect(model.closeDelay == 0)
  }

  @Test("kept within their ranges: up to 1 s to open, 2 s to close")
  func ranges() {
    #expect(IslandHoverDelays.clampedOpen(-1) == 0)
    #expect(IslandHoverDelays.clampedOpen(0.4) == 0.4)
    #expect(IslandHoverDelays.clampedOpen(5) == 1)
    #expect(IslandHoverDelays.clampedClose(0.27) == 0.27)
    #expect(IslandHoverDelays.clampedClose(9) == 2)
  }

  @Test("paused music stays 10 s in the closed island by default, as NotchNook; 0 to 16 s")
  @MainActor
  func idle() {
    let model = IslandModel()
    #expect(model.idleTimeout == 10)
    #expect(!model.musicLingers)
    #expect(IslandHoverDelays.clampedIdle(-3) == 0)
    #expect(IslandHoverDelays.clampedIdle(30) == 16)
    #expect(IslandHoverDelays.clampedIdle(4) == 4)
  }
}
