// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

@Suite("Month calendar")
struct MonthDaysTests {
  private func calendar(firstWeekday: Int) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
    calendar.firstWeekday = firstWeekday
    return calendar
  }

  private func date(_ month: Int, _ day: Int, _ hour: Int = 12, in calendar: Calendar) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)) ?? Date()
  }

  @Test("whole weeks from the first weekday cover the month")
  func weeks() {
    let monday = calendar(firstWeekday: 2)
    // December 2026 starts on a Tuesday and ends on a Thursday.
    let december = MonthDays.weeks(of: date(12, 23, in: monday), calendar: monday)
    #expect(december.count == 5)
    #expect(december.allSatisfy { $0.count == 7 })
    #expect(monday.component(.day, from: december[0][0]) == 30)
    #expect(monday.component(.day, from: december[0][1]) == 1)
    #expect(monday.component(.day, from: december[4][6]) == 3)
    let sunday = calendar(firstWeekday: 1)
    let weeks = MonthDays.weeks(of: date(12, 1, in: sunday), calendar: sunday)
    #expect(sunday.component(.day, from: weeks[0][0]) == 29)
    // August 2026 starts on a Saturday: six weeks from Monday.
    #expect(MonthDays.weeks(of: date(8, 10, in: monday), calendar: monday).count == 6)
  }

  @Test("a day's events: all-day first, then by start; one ending at midnight is not on the next day")
  func dayEvents() {
    let cal = calendar(firstWeekday: 2)
    let events = [
      WeekCalendar.Event(id: "late", title: "Late", start: date(12, 24, 18, in: cal), end: date(12, 24, 19, in: cal)),
      WeekCalendar.Event(
        id: "eve", title: "Eve", start: cal.startOfDay(for: date(12, 24, in: cal)),
        end: cal.startOfDay(for: date(12, 25, in: cal)), isAllDay: true),
      WeekCalendar.Event(id: "early", title: "Early", start: date(12, 24, 9, in: cal), end: date(12, 24, 10, in: cal)),
    ]
    #expect(MonthDays.events(events, on: date(12, 24, in: cal), calendar: cal).map(\.id) == ["eve", "early", "late"])
    #expect(MonthDays.events(events, on: date(12, 25, in: cal), calendar: cal).isEmpty)
    let days = [date(12, 23, 0, in: cal), date(12, 24, 0, in: cal), date(12, 25, 0, in: cal)]
    #expect(MonthDays.busyDays(events, in: days, calendar: cal) == [days[1]])
  }

  @Test("arriving at a month chooses today there, otherwise its first day")
  func selection() {
    let cal = calendar(firstWeekday: 2)
    let now = date(12, 23, in: cal)
    #expect(MonthDays.selection(in: date(12, 5, in: cal), now: now, calendar: cal) == now)
    let nextJanuary = date(1, 23, in: cal).addingTimeInterval(365 * 24 * 3600)
    let january = MonthDays.selection(in: nextJanuary, now: now, calendar: cal)
    #expect(cal.component(.day, from: january) == 1)
    #expect(cal.component(.month, from: january) == 1)
  }
}
