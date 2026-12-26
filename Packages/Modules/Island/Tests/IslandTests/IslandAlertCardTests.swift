// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import ModuleKit
import Testing

@testable import Island

@Suite("Island alert cards")
@MainActor
struct IslandAlertCardTests {
  private let notch = CGRect(x: 662, y: 950, width: 188, height: 32)
  private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
  private let done = NotchAlert(symbol: "timer", short: "Done", title: "Timer finished", tint: .orange)
  private var card: NotchAlert {
    NotchAlert(
      symbol: "timer", short: "Done", title: "Timer finished", tint: .orange,
      actions: [.init(id: "repeat", title: "Repeat", symbol: "arrow.clockwise", isPrimary: true)])
  }

  @Test("an alert without buttons stays beside the notch; one with buttons is a card under it")
  func presentation() {
    #expect(IslandActivity.alert(done).hasActions == false)
    #expect(IslandActivity.alert(card).hasActions)
    #expect(IslandActivity.track(title: "x").hasActions == false)
    #expect(IslandGeometry.presentation(isOpen: false, activity: .alert(done), hasNotch: true) == .compact)
    #expect(IslandGeometry.presentation(isOpen: false, activity: .alert(card), hasNotch: true) == .alertCard)
    #expect(IslandGeometry.presentation(isOpen: true, activity: .alert(card), hasNotch: true) == .expanded)
  }

  @Test("the card is as tall as the track peek and wider, for its buttons")
  func size() {
    let card = IslandGeometry.frame(for: .alertCard, notch: notch, screenFrame: screen)
    let peek = IslandGeometry.frame(for: .trackPeek, notch: notch, screenFrame: screen)
    #expect(card.height == peek.height)
    #expect(card.width == IslandGeometry.alertCardWidth + IslandGeometry.shoulderRadius * 2)
    #expect(card.maxY == notch.maxY)
  }

  @Test("a card waits longer than a notice beside the notch")
  func duration() {
    #expect(IslandModule.cardDuration > IslandModule.eventActivityDuration)
  }
}
