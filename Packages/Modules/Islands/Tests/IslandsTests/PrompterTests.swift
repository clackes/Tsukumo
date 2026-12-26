// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

/// NotchNook's Prompter, Scroll mode: the countdown, the scroll and the speed.
@Suite("Prompter")
@MainActor
struct PrompterTests {
  private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

  @Test("three seconds of countdown, then the text rises at the speed")
  func countdown() {
    let model = PrompterModel()
    #expect(model.offset(at: start) == 0 && model.countdownLeft(at: start) == nil)
    model.play(now: start)
    #expect(model.isRunning)
    #expect(model.countdownLeft(at: start) == 3)
    #expect(model.countdownLeft(at: start.addingTimeInterval(2.5)) == 1)
    #expect(model.countdownLeft(at: start.addingTimeInterval(3)) == nil)
    #expect(model.offset(at: start.addingTimeInterval(2)) == 0)
    #expect(model.offset(at: start.addingTimeInterval(4)) == PrompterModel.defaultSpeed)
    model.reset()
  }

  @Test("a pause keeps the place; during the countdown it goes back to the start")
  func pausing() {
    let model = PrompterModel()
    model.play(now: start)
    model.pause(now: start.addingTimeInterval(1))
    #expect(model.phase == .idle)
    model.play(now: start)
    model.pause(now: start.addingTimeInterval(5))
    #expect(model.phase == .paused(at: 2 * PrompterModel.defaultSpeed))
    // On again from there at once, without a countdown.
    model.play(now: start.addingTimeInterval(10))
    #expect(model.countdownLeft(at: start.addingTimeInterval(10)) == nil)
    #expect(model.offset(at: start.addingTimeInterval(11)) == 3 * PrompterModel.defaultSpeed)
    model.reset()
  }

  @Test("it stops at the end of the text; playing again starts over")
  func end() {
    let model = PrompterModel()
    model.travel = 60
    model.play(now: start)
    #expect(model.offset(at: start.addingTimeInterval(60)) == 60)
    #expect(model.endDate() == start.addingTimeInterval(3 + 60 / PrompterModel.defaultSpeed))
    model.pause(now: start.addingTimeInterval(30))
    #expect(model.phase == .paused(at: 60))
    model.play(now: start.addingTimeInterval(31))
    #expect(model.countdownLeft(at: start.addingTimeInterval(31)) == 3)
    model.reset()
  }

  @Test("the speed stays within 10–120 and changes without a jump")
  func speed() {
    let model = PrompterModel()
    var saved: [Double] = []
    model.onSpeedChange = { saved.append($0) }
    model.setSpeed(500)
    model.setSpeed(0)
    #expect(saved == [120, 10])
    model.setSpeed(30)
    model.play(now: start)
    let before = model.offset(at: start.addingTimeInterval(5))
    model.setSpeed(60, now: start.addingTimeInterval(5))
    #expect(model.offset(at: start.addingTimeInterval(5)) == before)
    #expect(model.offset(at: start.addingTimeInterval(6)) == before + 60)
    model.reset()
  }

  @Test("three text sizes, Medium as before; a step past the ends does nothing")
  func textSize() {
    let model = PrompterModel()
    var saved: [PrompterTextSize] = []
    model.onTextSizeChange = { saved.append($0) }
    #expect(model.textSize == .medium)
    #expect(PrompterTextSize.medium.points(wide: true) == 17)
    #expect(PrompterTextSize.medium.points(wide: false) == 14)
    model.stepTextSize(1)
    model.stepTextSize(1)
    model.stepTextSize(-1)
    model.stepTextSize(-1)
    model.stepTextSize(-1)
    #expect(saved == [.large, .medium, .small])
    #expect(model.textSize == .small)
    #expect(PrompterTextSize.allCases.map { $0.points(wide: false) } == [12, 14, 17])
    #expect(PrompterTextSize(rawValue: "huge") == nil)
  }
}
