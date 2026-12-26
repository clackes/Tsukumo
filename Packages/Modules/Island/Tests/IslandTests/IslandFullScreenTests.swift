// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Testing

@testable import Island

/// NotchNook's "hide in full-screen apps".
@Suite("Island in full-screen apps")
@MainActor
struct IslandFullScreenTests {
  @Test("off by default: the island stays above full-screen apps, as before")
  func defaults() {
    #expect(!IslandModel().hidesInFullScreen)
  }
}
