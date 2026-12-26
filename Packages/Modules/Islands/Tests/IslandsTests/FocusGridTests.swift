// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

/// Swivora's contribution grid, filled by the Pomodoro's focus sessions.
@Suite("Focus Grid")
struct FocusGridTests {
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
    calendar.firstWeekday = 2
    return calendar
  }

  private func day(_ text: String, hour: Int = 12) -> Date {
    let parts = text.split(separator: "-").compactMap { Int($0) }
    return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour)) ?? .now
  }

  @Test("sessions add up by local day; days past a year and a week go")
  func record() {
    var log = FocusLog()
    log.record(at: day("2026-12-24", hour: 0), calendar: calendar)
    log.record(at: day("2026-12-24", hour: 23), calendar: calendar)
    #expect(log.count(on: day("2026-12-24"), calendar: calendar) == 2)
    #expect(FocusLog.key(for: day("2026-01-05"), calendar: calendar) == "2026-01-05")
    var old = FocusLog(days: ["2025-01-01": 3, "2026-12-01": 1])
    old.record(at: day("2026-12-24"), calendar: calendar)
    #expect(old.days["2025-01-01"] == nil)
    #expect(old.days["2026-12-01"] == 1)
  }

  @Test("weeks from the first weekday, the current one last, the future empty")
  func grid() throws {
    let log = FocusLog(days: ["2026-12-21": 1, "2026-12-24": 4, "2026-12-14": 2])
    // Thursday 24 Dec 2026; weeks start on Monday.
    let grid = log.grid(weeks: 2, endingAt: day("2026-12-24"), calendar: calendar)
    #expect(grid.count == 2)
    let current = try #require(grid.last)
    #expect(current == [1, 0, 0, 4, nil, nil, nil])
    #expect(grid.first?.first == 2)
    #expect(log.grid(weeks: 0, endingAt: .now, calendar: calendar).isEmpty)
  }

  @Test("the streak counts back from today, or from yesterday before today's first")
  func streak() {
    let log = FocusLog(days: ["2026-12-21": 1, "2026-12-22": 1, "2026-12-23": 2])
    #expect(log.streak(endingAt: day("2026-12-23"), calendar: calendar) == 3)
    #expect(log.streak(endingAt: day("2026-12-24"), calendar: calendar) == 3)
    #expect(log.streak(endingAt: day("2026-12-25"), calendar: calendar) == 0)
  }

  @Test("GitHub's five shades, against the busiest day")
  func levels() {
    #expect(FocusLog.level(0, busiest: 8) == 0)
    #expect(FocusLog.level(1, busiest: 8) == 1)
    #expect(FocusLog.level(4, busiest: 8) == 2)
    #expect(FocusLog.level(8, busiest: 8) == 4)
    #expect(FocusLog.level(1, busiest: 1) == 4)
  }

  @Test("as many square weeks as fit")
  func weeks() {
    // 7 cells of 10 pt and 6 gaps of 2 pt: 82 pt tall; 10 + 2 per week.
    #expect(FocusLog.weeks(width: 118, height: 82, gap: 2) == 10)
    #expect(FocusLog.weeks(width: 300, height: 5, gap: 2) == 0)
  }

  @Test("the model keeps what it records")
  @MainActor
  func model() {
    let model = FocusLogModel()
    var saved: FocusLog?
    model.onChange = { saved = $0 }
    model.recordSession()
    #expect(saved == model.log)
    #expect(model.log.count(on: .now, calendar: .current) == 1)
  }
}
