// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Island

@Suite("Up Next widget")
struct UpNextTests {
  /// Tuesday 22 Dec 2026, 12:00 UTC.
  private let now = Date(timeIntervalSince1970: 1_797_897_600 + 12 * 3600)

  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    return calendar
  }

  private func event(_ id: String, from start: TimeInterval, minutes: Double = 30) -> UpcomingEvent {
    let begin = now.addingTimeInterval(start)
    return UpcomingEvent(id: id, title: id, start: begin, end: begin.addingTimeInterval(minutes * 60))
  }

  @Test func upcomingSkipsFinishedAndSortsByStart() {
    let events = [
      event("later", from: 3 * 3600),
      event("morning", from: -3 * 3600),
      event("ongoing", from: -600),
      event("soon", from: 900),
    ]
    #expect(CalendarLogic.upcoming(from: events, now: now).map(\.id) == ["ongoing", "soon", "later"])
    #expect(CalendarLogic.upcoming(from: events, now: now, limit: 1).map(\.id) == ["ongoing"])
  }

  @Test func todayCountsFinishedEventsButNotTomorrow() {
    let events = [
      event("morning", from: -3 * 3600),
      event("soon", from: 900),
      event("tomorrow", from: 20 * 3600),
    ]
    #expect(CalendarLogic.eventsToday(in: events, now: now, calendar: calendar) == 2)
    #expect(CalendarLogic.eventsToday(in: [], now: now, calendar: calendar) == 0)
  }
}
