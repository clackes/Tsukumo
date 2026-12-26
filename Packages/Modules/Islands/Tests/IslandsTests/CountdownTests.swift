// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

@MainActor
@Suite("Timer countdown")
struct CountdownTests {
  @Test("reaching zero ends the countdown and tells the module once")
  func finishes() async throws {
    let countdown = CountdownModel()
    countdown.playsSound = false
    var finished = 0
    countdown.onFinish = { finished += 1 }
    countdown.start(0.05)
    #expect(countdown.isRunning)
    try await Task.sleep(for: .milliseconds(400))
    #expect(!countdown.isRunning)
    #expect(finished == 1)
  }

  @Test("a reset or a pause never reaches the notice")
  func cancelled() async throws {
    let countdown = CountdownModel()
    countdown.playsSound = false
    var finished = 0
    countdown.onFinish = { finished += 1 }
    countdown.start(0.05)
    countdown.reset()
    countdown.start(0.05)
    countdown.pause()
    try await Task.sleep(for: .milliseconds(300))
    #expect(finished == 0)
    #expect(countdown.remainingWhenPaused != nil)
  }

  @Test("the ruler: whole minutes from one to sixty; a chosen duration waits for start")
  func ruler() {
    #expect(TimerRuler.seconds(at: 0) == 60)
    #expect(TimerRuler.seconds(at: 0.5) == 30 * 60)
    #expect(TimerRuler.seconds(at: 1.4) == 60 * 60)
    #expect(TimerRuler.lit(0) == 0)
    #expect(TimerRuler.lit(60) == 1)
    #expect(TimerRuler.lit(10 * 60) == 5)
    #expect(TimerRuler.lit(2 * 60 * 60) == TimerRuler.ticks)
    let countdown = CountdownModel()
    countdown.select(10 * 60)
    #expect(countdown.lastDuration == 10 * 60)
    #expect(!countdown.isRunning)
    countdown.select(5)
    #expect(countdown.lastDuration == 60)
  }

  @Test("a duration chosen while paused drops the pause; while running it is ignored")
  func selectWhilePausedOrRunning() {
    let countdown = CountdownModel()
    countdown.playsSound = false
    countdown.start(600)
    countdown.select(120)
    #expect(countdown.lastDuration == 600)
    countdown.pause()
    countdown.select(120)
    #expect(countdown.remainingWhenPaused == nil)
    #expect(countdown.lastDuration == 120)
    countdown.reset()
  }
}
