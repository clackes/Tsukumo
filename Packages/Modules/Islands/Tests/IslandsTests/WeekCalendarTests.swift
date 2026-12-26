// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

@Suite("Week widget")
struct WeekCalendarTests {
  private func calendar(firstWeekday: Int) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
    calendar.firstWeekday = firstWeekday
    return calendar
  }

  private func date(_ day: Int, _ hour: Int = 12, in calendar: Calendar) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)) ?? Date()
  }

  @Test("the week starts on the user's first weekday and holds today")
  func days() {
    let monday = calendar(firstWeekday: 2)
    let days = WeekCalendar.days(containing: date(22, in: monday), calendar: monday)
    #expect(days.count == 7)
    #expect(monday.component(.day, from: days[0]) == 21)
    #expect(monday.component(.day, from: days[6]) == 27)
    let sunday = calendar(firstWeekday: 1)
    #expect(
      sunday.component(.day, from: WeekCalendar.days(containing: date(22, in: sunday), calendar: sunday)[0]) == 20)
  }

  @Test("events count on every day they touch; ending at midnight is not the next day")
  func counts() {
    let cal = calendar(firstWeekday: 2)
    let events: [(start: Date, end: Date)] = [
      (date(22, 9, in: cal), date(22, 10, in: cal)),
      (date(22, 19, in: cal), date(22, 21, in: cal)),
      // Overnight, Wednesday to Thursday.
      (date(23, 22, in: cal), date(24, 2, in: cal)),
      // All day Friday: midnight to midnight.
      (date(25, 0, in: cal), date(26, 0, in: cal)),
    ]
    let week = WeekCalendar.week(containing: date(22, in: cal), events: events, calendar: cal)
    #expect(week.map(\.events) == [0, 2, 1, 1, 1, 0, 0])
    #expect(week.map(\.isToday) == [false, true, false, false, false, false, false])
  }

  @Test("Today lists what is not over, soonest first, for seven days; the tile names today's")
  func upcoming() {
    let cal = calendar(firstWeekday: 2)
    let now = date(22, 12, in: cal)
    func event(_ id: String, _ start: Date, _ end: Date) -> WeekCalendar.Event {
      WeekCalendar.Event(id: id, title: id, start: start, end: end)
    }
    let events = [
      event("later", date(28, 9, in: cal), date(28, 10, in: cal)),
      event("over", date(22, 9, in: cal), date(22, 10, in: cal)),
      event("dinner", date(22, 19, in: cal), date(22, 21, in: cal)),
      event("lunch", date(22, 11, in: cal), date(22, 13, in: cal)),
      event("tomorrow", date(23, 9, in: cal), date(23, 10, in: cal)),
      // Midnight starting the eighth day: past the horizon.
      event("far", date(29, 0, in: cal), date(29, 12, in: cal)),
    ]
    let coming = WeekCalendar.upcoming(events, now: now, calendar: cal)
    #expect(coming.map(\.id) == ["lunch", "dinner", "tomorrow", "later"])
    #expect(WeekCalendar.restOfToday(events, now: now, calendar: cal).map(\.id) == ["lunch", "dinner"])
    let evening = date(22, 22, in: cal)
    #expect(WeekCalendar.restOfToday(events, now: evening, calendar: cal).isEmpty)
  }
}
