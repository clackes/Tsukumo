// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import ModuleKit

/// "Timer finished" with Repeat and Stop as a card under the notch, as NotchNook's
/// cards, when the strip beside the notch (which has its own card) is off. The Island
/// module shows it and sends the press back on the bus; without the Island it is the
/// usual pill on screen.
enum TimerCard {
  static let repeatAction = "repeat"
  static let stopAction = "stop"

  static func alert() -> NotchAlert {
    NotchAlert(
      symbol: "timer", short: String(localized: "Done"), title: String(localized: "Timer finished"), tint: .orange,
      actions: [
        .init(id: repeatAction, title: String(localized: "Repeat"), symbol: "arrow.clockwise", isPrimary: true),
        .init(id: stopAction, title: String(localized: "Stop"), symbol: "stop.fill"),
      ])
  }

  /// Whether a press asks the card's timer to run again: Repeat, on the latest card.
  static func repeats(_ response: NotchAlertResponse, card: UUID?) -> Bool {
    response.alertID == card && response.actionID == repeatAction
  }
}

extension IslandsModule {
  func showTimerCard() {
    let card = TimerCard.alert()
    timerCardID = card.id
    let notice = self.notice ?? ScreenNotice()
    self.notice = notice
    context.events.notify(card, fallback: notice)
  }

  /// The presses on the timer card: one suspended task while Islands runs, woken only
  /// when a card button is pressed.
  func listenForTimerCards() async {
    let (stream, subscription) = await context.events.subscribe(to: .notchAlertResponses)
    context.resources.addSubscription(subscription)
    let task = Task { [weak self] in
      for await response in stream {
        guard let self else { continue }
        pomodoroResponded(response)
        guard TimerCard.repeats(response, card: timerCardID) else { continue }
        timerCardID = nil
        if let countdown { countdown.start(countdown.lastDuration) }
      }
    }
    context.resources.addTask(task)
  }
}
