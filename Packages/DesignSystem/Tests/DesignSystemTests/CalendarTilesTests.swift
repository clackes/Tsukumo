// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import DesignSystem

@Suite("Calendar tiles")
struct CalendarTilesTests {
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
    calendar.locale = Locale(identifier: "en_US_POSIX")
    return calendar
  }

  private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? Date()
  }

  @Test("when: now, today's time, tomorrow, then the weekday")
  func when() {
    let now = date(22, 12)
    var time = Date.FormatStyle(date: .omitted, time: .shortened)
    time.timeZone = calendar.timeZone
    #expect(CalendarTint.when(date(22, 11), now: now, calendar: calendar) == String(localized: "Now"))
    #expect(CalendarTint.when(date(22, 19, 30), now: now, calendar: calendar) == date(22, 19, 30).formatted(time))
    #expect(CalendarTint.when(date(23, 9), now: now, calendar: calendar).hasPrefix("Tomorrow"))
    var weekday = Date.FormatStyle.dateTime.weekday(.abbreviated)
    weekday.timeZone = calendar.timeZone
    #expect(
      CalendarTint.when(date(24, 9), now: now, calendar: calendar)
        == date(24, 9).formatted(weekday) + " " + date(24, 9).formatted(time))
  }

  @Test("an all-day event has no time: all day today, then tomorrow or the weekday")
  func allDay() {
    let now = date(22, 12)
    let when = { (start: Date) in CalendarTint.when(start, now: now, isAllDay: true, calendar: calendar) }
    #expect(when(date(22, 0)) == String(localized: "All day"))
    #expect(when(date(23, 0)) == String(localized: "Tomorrow"))
    var weekday = Date.FormatStyle.dateTime.weekday(.abbreviated)
    weekday.timeZone = calendar.timeZone
    #expect(when(date(25, 0)) == date(25, 0).formatted(weekday))
  }

  @Test("a list shows the rows that fit whole, none cut")
  func fittingRows() {
    #expect(FittingVStack.fittingCount([12, 28, 28, 28, 28], spacing: 4, available: 140) == 5)
    #expect(FittingVStack.fittingCount([12, 28, 28, 28, 28], spacing: 4, available: 139) == 4)
    #expect(FittingVStack.fittingCount([12, 41, 41, 41, 41], spacing: 4, available: 140) == 3)
    #expect(FittingVStack.fittingCount([12, 28], spacing: 4, available: 100) == 2)
    #expect(FittingVStack.fittingCount([30], spacing: 4, available: 20) == 0)
    #expect(FittingVStack.fittingCount([], spacing: 4, available: 20) == 0)
  }
}
