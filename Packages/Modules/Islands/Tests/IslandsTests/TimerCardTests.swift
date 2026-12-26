// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import Testing

@testable import Islands

@Suite("Timer card under the notch")
@MainActor
struct TimerCardTests {
  @Test("the card offers Repeat first and filled, then Stop")
  func buttons() {
    let card = TimerCard.alert()
    #expect(card.actions.map(\.id) == [TimerCard.repeatAction, TimerCard.stopAction])
    #expect(card.actions.map(\.isPrimary) == [true, false])
    #expect(card.symbol == "timer")
  }

  @Test("only Repeat on the latest card starts the timer again")
  func repeats() {
    let card = TimerCard.alert()
    let older = TimerCard.alert()
    #expect(TimerCard.repeats(NotchAlertResponse(alertID: card.id, actionID: TimerCard.repeatAction), card: card.id))
    #expect(!TimerCard.repeats(NotchAlertResponse(alertID: card.id, actionID: TimerCard.stopAction), card: card.id))
    #expect(!TimerCard.repeats(NotchAlertResponse(alertID: older.id, actionID: TimerCard.repeatAction), card: card.id))
    #expect(!TimerCard.repeats(NotchAlertResponse(alertID: card.id, actionID: TimerCard.repeatAction), card: nil))
  }
}
