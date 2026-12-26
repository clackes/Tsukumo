// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import Observation

/// NotchNook's Pomodoro: Focus and Break in turn, a long break after the last round.
enum PomodoroPhase: String, Sendable {
  case focus, shortBreak, longBreak

  var isBreak: Bool { self != .focus }

  var title: String {
    switch self {
    case .focus: String(localized: "Focus")
    case .shortBreak: String(localized: "Break")
    case .longBreak: String(localized: "Long Break")
    }
  }

  var symbol: String { isBreak ? "cup.and.saucer.fill" : "brain.head.profile" }
}

/// Where the cycle stands: a phase, in a round counted from 1.
struct PomodoroStep: Equatable, Sendable {
  let phase: PomodoroPhase
  let round: Int

  static let first = PomodoroStep(phase: .focus, round: 1)
}

/// A preset: the three lengths and the rounds before the long break.
struct PomodoroPlan: Equatable, Sendable, Identifiable {
  let id: String
  let focus: TimeInterval
  let shortBreak: TimeInterval
  let longBreak: TimeInterval
  var rounds = 4

  static let classic = PomodoroPlan(id: "classic", focus: 25 * 60, shortBreak: 5 * 60, longBreak: 15 * 60)
  static let long = PomodoroPlan(id: "long", focus: 50 * 60, shortBreak: 10 * 60, longBreak: 20 * 60)
  static let short = PomodoroPlan(id: "short", focus: 15 * 60, shortBreak: 3 * 60, longBreak: 10 * 60)
  static let all = [classic, long, short]

  /// "25/5": the focus and the short break, in minutes.
  var label: String { "\(Int(focus / 60))/\(Int(shortBreak / 60))" }

  func duration(_ phase: PomodoroPhase) -> TimeInterval {
    switch phase {
    case .focus: focus
    case .shortBreak: shortBreak
    case .longBreak: longBreak
    }
  }

  /// The step after `step`: a break after each focus (the long one after the last
  /// round), then the next round's focus; after the long break, round 1 again.
  func next(after step: PomodoroStep) -> PomodoroStep {
    switch step.phase {
    case .focus:
      PomodoroStep(phase: step.round >= rounds ? .longBreak : .shortBreak, round: step.round)
    case .shortBreak:
      PomodoroStep(phase: .focus, round: min(step.round + 1, rounds))
    case .longBreak:
      .first
    }
  }
}

/// The Pomodoro shared by every Pomodoro widget. As the Timer's countdown, the only
/// wakeup is a single sleep to the end of the phase, cancelled with the module.
@MainActor
@Observable
final class PomodoroModel {
  private(set) var plan = PomodoroPlan.classic
  private(set) var step = PomodoroStep.first
  private(set) var end: Date?
  private(set) var remainingWhenPaused: TimeInterval?
  /// A phase ran out: the one that ended and the one now waiting to start.
  @ObservationIgnored var onPhaseEnd: (@MainActor (_ ended: PomodoroStep, _ next: PomodoroStep) -> Void)?
  @ObservationIgnored var onPlanChange: (@MainActor (PomodoroPlan) -> Void)?
  @ObservationIgnored var playsSound = true
  /// The card under the notch whose Start would begin the next phase.
  @ObservationIgnored var cardID: UUID?
  @ObservationIgnored private var finish: Task<Void, Never>?

  var isRunning: Bool { end != nil }
  var isPaused: Bool { remainingWhenPaused != nil }
  /// Started at least once in this cycle: running, paused, or past the first focus.
  var isUnderway: Bool { isRunning || isPaused || step != .first }

  /// Starts the phase waiting, or resumes a paused one.
  func start() {
    let seconds = remainingWhenPaused ?? plan.duration(step.phase)
    remainingWhenPaused = nil
    schedule(seconds)
  }

  func pause() {
    guard let end else { return }
    remainingWhenPaused = max(0, end.timeIntervalSinceNow)
    self.end = nil
    finish?.cancel()
  }

  /// Back to the first focus, nothing running.
  func reset() {
    finish?.cancel()
    end = nil
    remainingWhenPaused = nil
    step = .first
    cardID = nil
  }

  /// The next phase, waiting to start (as at the end of one, without the card).
  func skip() {
    finish?.cancel()
    end = nil
    remainingWhenPaused = nil
    step = plan.next(after: step)
  }

  /// Another preset, only while nothing runs; a paused phase starts over at its length.
  func choose(_ plan: PomodoroPlan) {
    guard end == nil, plan != self.plan else { return }
    self.plan = plan
    remainingWhenPaused = nil
    onPlanChange?(plan)
  }

  /// The phase ran out: the next one waits, a sound plays and the card is asked for.
  func phaseEnded() {
    let ended = step
    finish?.cancel()
    end = nil
    remainingWhenPaused = nil
    step = plan.next(after: ended)
    if playsSound { NSSound(named: "Glass")?.play() }
    onPhaseEnd?(ended, step)
  }

  private func schedule(_ seconds: TimeInterval) {
    finish?.cancel()
    end = Date().addingTimeInterval(seconds)
    finish = Task { [weak self] in
      try? await Task.sleep(for: .seconds(seconds))
      guard !Task.isCancelled, let self else { return }
      self.phaseEnded()
    }
  }
}

/// The card under the notch at the end of a phase, as NotchNook's: what ended, and a
/// button that starts the next phase. "Later" leaves it waiting in the widget.
enum PomodoroCard {
  static let startAction = "pomodoro.start"
  static let laterAction = "pomodoro.later"

  static func alert(ended: PomodoroStep, next: PomodoroStep) -> NotchAlert {
    let start = next.phase.isBreak ? String(localized: "Start Break") : String(localized: "Start Focus")
    return NotchAlert(
      symbol: next.phase.symbol, short: next.phase.isBreak ? String(localized: "Break") : String(localized: "Focus"),
      title: ended.phase.isBreak ? String(localized: "Break over") : String(localized: "Focus done"),
      tint: next.phase.isBreak ? .green : .red,
      actions: [
        .init(id: startAction, title: start, symbol: "play.fill", isPrimary: true),
        .init(id: laterAction, title: String(localized: "Later"), symbol: "clock"),
      ])
  }

  /// Whether a press starts the next phase: Start, on the latest card.
  static func starts(_ response: NotchAlertResponse, card: UUID?) -> Bool {
    response.alertID == card && response.actionID == startAction
  }
}
