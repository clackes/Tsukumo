// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import Testing

@testable import Islands

/// NotchNook's Pomodoro: the cycle, the widget's model and the card.
@Suite("Pomodoro")
@MainActor
struct PomodoroTests {
  private func model() -> PomodoroModel {
    let model = PomodoroModel()
    model.playsSound = false
    return model
  }

  @Test("four focuses with short breaks between, a long break after the last, then round 1")
  func cycle() {
    let plan = PomodoroPlan.classic
    var step = PomodoroStep.first
    var phases: [PomodoroPhase] = []
    for _ in 0..<9 {
      phases.append(step.phase)
      step = plan.next(after: step)
    }
    #expect(
      phases == [
        .focus, .shortBreak, .focus, .shortBreak, .focus, .shortBreak, .focus, .longBreak, .focus,
      ])
    #expect(plan.next(after: PomodoroStep(phase: .focus, round: 4)) == PomodoroStep(phase: .longBreak, round: 4))
    #expect(plan.next(after: PomodoroStep(phase: .longBreak, round: 4)) == .first)
  }

  @Test("the presets: 25/5/15, 50/10/20 and 15/3/10")
  func plans() {
    #expect(PomodoroPlan.all.map(\.label) == ["25/5", "50/10", "15/3"])
    #expect(PomodoroPlan.classic.duration(.longBreak) == 15 * 60)
    #expect(PomodoroPlan.long.duration(.focus) == 50 * 60)
    #expect(Set(PomodoroPlan.all.map(\.id)).count == 3)
  }

  @Test("start, pause, resume and reset")
  func controls() throws {
    let model = model()
    #expect(!model.isUnderway)
    model.start()
    let end = try #require(model.end)
    #expect(abs(end.timeIntervalSinceNow - 25 * 60) < 2)
    model.pause()
    #expect(!model.isRunning && model.isPaused && model.isUnderway)
    let left = try #require(model.remainingWhenPaused)
    model.start()
    #expect(abs((model.end?.timeIntervalSinceNow ?? 0) - left) < 2)
    model.reset()
    #expect(!model.isRunning && !model.isPaused && model.step == .first)
  }

  @Test("a phase that ends leaves the next one waiting and asks for the card")
  func phaseEnd() {
    let model = model()
    var ends: [(PomodoroStep, PomodoroStep)] = []
    model.onPhaseEnd = { ends.append(($0, $1)) }
    model.start()
    model.phaseEnded()
    #expect(!model.isRunning)
    #expect(model.step == PomodoroStep(phase: .shortBreak, round: 1))
    #expect(ends.count == 1)
    #expect(ends.first?.0 == .first)
    #expect(ends.first?.1 == PomodoroStep(phase: .shortBreak, round: 1))
  }

  @Test("skip moves on without a card; a preset changes only while nothing runs")
  func skipAndChoose() {
    let model = model()
    var asked = 0
    model.onPhaseEnd = { _, _ in asked += 1 }
    var saved: [String] = []
    model.onPlanChange = { saved.append($0.id) }
    model.skip()
    #expect(model.step.phase == .shortBreak && asked == 0)
    model.choose(.long)
    #expect(model.plan == .long && saved == ["long"])
    model.start()
    model.choose(.short)
    #expect(model.plan == .long && saved == ["long"])
  }

  @Test("the card names what ended and starts what comes next, on the latest card only")
  func card() {
    let toBreak = PomodoroCard.alert(ended: .first, next: PomodoroStep(phase: .shortBreak, round: 1))
    #expect(toBreak.actions.map(\.id) == [PomodoroCard.startAction, PomodoroCard.laterAction])
    #expect(toBreak.actions.first?.isPrimary == true)
    #expect(toBreak.tint == .green)
    let toFocus = PomodoroCard.alert(ended: PomodoroStep(phase: .shortBreak, round: 1), next: .first)
    #expect(toFocus.tint == .red)
    #expect(toFocus.short.count <= 6)
    let start = NotchAlertResponse(alertID: toFocus.id, actionID: PomodoroCard.startAction)
    #expect(PomodoroCard.starts(start, card: toFocus.id))
    #expect(!PomodoroCard.starts(start, card: toBreak.id))
    #expect(
      !PomodoroCard.starts(
        NotchAlertResponse(alertID: toFocus.id, actionID: PomodoroCard.laterAction), card: toFocus.id))
  }
}
