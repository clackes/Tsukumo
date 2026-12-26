// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import Testing

@testable import Island

@Suite("Island track peek")
@MainActor
struct IslandTrackPeekTests {
  private let notch = CGRect(x: 662, y: 950, width: 188, height: 32)
  private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
  private let track = IslandActivity.track(title: "Song")

  @Test("beside the notch by default, as before")
  func defaults() {
    #expect(IslandModel().trackChangePeeks == false)
    #expect(IslandGeometry.presentation(isOpen: false, activity: track, hasNotch: true) == .compact)
  }

  @Test("with the card on, only a track change peeks; an open island stays open")
  func peeks() {
    #expect(
      IslandGeometry.presentation(isOpen: false, activity: track, hasNotch: true, peeksTracks: true) == .trackPeek)
    #expect(
      IslandGeometry.presentation(
        isOpen: false, activity: .charging(percent: 50), hasNotch: true, peeksTracks: true) == .compact)
    #expect(IslandGeometry.presentation(isOpen: true, activity: track, hasNotch: true, peeksTracks: true) == .expanded)
    #expect(IslandGeometry.presentation(isOpen: false, activity: nil, hasNotch: true, peeksTracks: true) == .collapsed)
  }

  @Test("the card is NotchNook's 315 × 77 pt under a 32 pt notch, plus the fillets")
  func size() {
    let frame = IslandGeometry.frame(for: .trackPeek, notch: notch, screenFrame: screen)
    #expect(frame.width == IslandGeometry.trackPeekWidth + IslandGeometry.shoulderRadius * 2)
    #expect(frame.height == 77)
    #expect(frame.maxY == notch.maxY)
    #expect(abs(frame.midX - notch.midX) <= 0.5)
  }
}
