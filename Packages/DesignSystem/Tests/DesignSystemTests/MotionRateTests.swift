// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Testing

@testable import DesignSystem

@Suite("The rate of Tsukumo's own animations")
struct MotionRateTests {
  @Test("the screen's own, and never above 60 in Low Power Mode")
  func frames() {
    #expect(MotionRate.frames(screen: 60, lowPower: false) == 60)
    #expect(MotionRate.frames(screen: 120, lowPower: false) == 120)
    #expect(MotionRate.frames(screen: 120, lowPower: true) == 60)
    #expect(MotionRate.frames(screen: 50, lowPower: true) == 50)
    #expect(MotionRate.frames(screen: 0, lowPower: false) == 60)
  }
}
