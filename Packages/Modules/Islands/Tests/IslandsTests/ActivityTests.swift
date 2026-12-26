// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

@Suite("Activity grid")
struct ActivityTests {
  /// Tuesday 22 Dec 2026, noon UTC.
  private let today = Date(timeIntervalSince1970: 1_797_897_600 + 12 * 3600)

  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    calendar.firstWeekday = 2
    return calendar
  }

  private func day(_ offset: Int) -> Date {
    calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: today)) ?? today
  }

  @Test func countsPerDay() {
    let counts = ActivityGrid.counts(
      [today, today.addingTimeInterval(3600), today.addingTimeInterval(-86_400)], calendar: calendar)
    #expect(counts[day(0)] == 2)
    #expect(counts[day(-1)] == 1)
    #expect(counts.count == 2)
  }

  @Test func columnsEndWithToday() throws {
    let columns = ActivityGrid.columns(counts: [day(0): 3], today: today, weeks: 2, calendar: calendar)
    #expect(columns.count == 2)
    #expect(columns.allSatisfy { $0.count == 7 })
    // Monday first: the last column is Mon 21 and Tue 22, then nothing.
    let monday = try #require(columns[1][0])
    let tuesday = try #require(columns[1][1])
    #expect(monday.date == day(-1))
    #expect(tuesday.date == day(0))
    #expect(tuesday.count == 3)
    #expect(columns[1][2] == nil)
    #expect(columns[0].compactMap(\.self).count == 7)
    #expect(columns[0][0]?.date == day(-8))
  }

  @Test func levels() {
    #expect(ActivityGrid.thresholds([]) == [1, 1, 1])
    let thresholds = ActivityGrid.thresholds([0, 0, 1, 2, 3, 4])
    #expect(thresholds == [2, 3, 4])
    #expect(ActivityGrid.level(0, thresholds: thresholds) == 0)
    #expect(ActivityGrid.level(1, thresholds: thresholds) == 1)
    #expect(ActivityGrid.level(2, thresholds: thresholds) == 1)
    #expect(ActivityGrid.level(3, thresholds: thresholds) == 2)
    #expect(ActivityGrid.level(9, thresholds: thresholds) == 4)
  }

  @Test func monthLabelsSkipACrampedFirstMonth() {
    // Six weeks from Mon 16 Nov: November has two columns, December starts in the third.
    let columns = ActivityGrid.columns(counts: [:], today: today, weeks: 6, calendar: calendar)
    let starts = ActivityGrid.monthStarts(columns, calendar: calendar)
    #expect(starts.map(\.column) == [2])
    #expect(starts.first.map { calendar.component(.month, from: $0.month) } == 12)
  }
}
