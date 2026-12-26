// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

@Suite("Clock month")
struct MonthGridTests {
  private func calendar(firstWeekday: Int) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US_POSIX")
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    calendar.firstWeekday = firstWeekday
    return calendar
  }

  private func date(_ year: Int, _ month: Int, _ day: Int, in calendar: Calendar) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
  }

  @Test("Weeks start on Monday where the calendar says so")
  func mondayFirst() {
    let calendar = calendar(firstWeekday: 2)
    let grid = MonthGrid(date: date(2026, 12, 18, in: calendar), calendar: calendar)
    #expect(grid.weekdays == ["M", "T", "W", "T", "F", "S", "S"])
    #expect(grid.weeks.count == 5)
    #expect(grid.weeks[0] == [nil, 1, 2, 3, 4, 5, 6])
    #expect(grid.weeks[4] == [28, 29, 30, 31, nil, nil, nil])
    #expect(grid.today == 18)
  }

  @Test("Sunday first, and a month that needs six rows")
  func sundayFirstAndSixWeeks() {
    let sunday = calendar(firstWeekday: 1)
    let december = MonthGrid(date: date(2026, 12, 1, in: sunday), calendar: sunday)
    #expect(december.weekdays.first == "S")
    #expect(december.weeks[0] == [nil, nil, 1, 2, 3, 4, 5])

    let monday = calendar(firstWeekday: 2)
    let august = MonthGrid(date: date(2026, 8, 31, in: monday), calendar: monday)
    #expect(august.weeks.count == 6)
    #expect(august.weeks[0] == [nil, nil, nil, nil, nil, 1, 2])
    #expect(august.weeks[5] == [31, nil, nil, nil, nil, nil, nil])
  }

  @Test("A month that fills exact weeks has no empty row")
  func exactWeeks() {
    let sunday = calendar(firstWeekday: 1)
    let february = MonthGrid(date: date(2026, 2, 10, in: sunday), calendar: sunday)
    #expect(february.weeks.count == 4)
    #expect(february.weeks.allSatisfy { $0.count == 7 })
    #expect(february.weeks.flatMap { $0 }.compactMap { $0 } == Array(1...28))
  }
}

@Suite("Clock in the dock")
struct DockClockTests {
  @Test("the day, then the weekday's short name in capitals, as DockFix's \"5 SAT\"")
  func dockDate() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12)) ?? .distantPast
    #expect(ClockWidget.dockDate(date, locale: Locale(identifier: "en_US")) == "23 WED")
    #expect(ClockWidget.dockDate(date, locale: Locale(identifier: "it_IT")) == "23 MER")
    let english = Locale(identifier: "en_US")
    #expect(ClockWidget.dockDate(date, style: .weekdayDay, locale: english) == "23 WED")
    #expect(ClockWidget.dockDate(date, style: .full, locale: english)?.contains("Wednesday") == true)
    #expect(ClockWidget.dockDate(date, style: .none, locale: english) == nil)
  }
}
