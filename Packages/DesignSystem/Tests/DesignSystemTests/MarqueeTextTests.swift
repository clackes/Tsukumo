// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Testing

@testable import DesignSystem

/// Long text that slides to show its end (NotchNook's live activities).
@Suite("Marquee text")
struct MarqueeTextTests {
  @Test("it slides only by what does not fit, and not for a point or two")
  func overflow() {
    #expect(MarqueeText.overflow(text: 120, box: 200) == 0)
    #expect(MarqueeText.overflow(text: 200.5, box: 200) == 0)
    #expect(MarqueeText.overflow(text: 260.2, box: 200) == 61)
    #expect(MarqueeText.overflow(text: 0, box: 200) == 0)
    #expect(MarqueeText.overflow(text: 300, box: 0) == 0)
  }

  @Test("at 30 points a second, after a pause of a second and a half, three times")
  func timing() {
    #expect(MarqueeText.slideDuration(60) == 2)
    #expect(MarqueeText.pause == .seconds(1.5))
    #expect(MarqueeText.rounds == 3)
  }
}
