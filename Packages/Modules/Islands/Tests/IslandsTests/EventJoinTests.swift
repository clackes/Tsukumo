// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

/// NotchNook's Join on the next meeting, in the edge islands' Up Next, Today and month.
@Suite("Join a meeting")
struct EventJoinTests {
  private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
  private let link = URL(string: "https://meet.google.com/abc-defg-hij")

  private func event(in minutes: Double, lasting: Double = 30, link: URL?) -> WeekCalendar.Event {
    let start = now.addingTimeInterval(minutes * 60)
    return WeekCalendar.Event(
      id: "e", title: "Standup", start: start, end: start.addingTimeInterval(lasting * 60), joinURL: link)
  }

  @Test("a meeting starting within the hour, or under way, offers its link")
  func offered() {
    #expect(WeekCalendar.joinURL(for: event(in: 10, link: link), now: now) == link)
    #expect(WeekCalendar.joinURL(for: event(in: 60, link: link), now: now) == link)
    #expect(WeekCalendar.joinURL(for: event(in: -20, link: link), now: now) == link)
  }

  @Test("later, finished or without a link, no Join")
  func notOffered() {
    #expect(WeekCalendar.joinURL(for: event(in: 61, link: link), now: now) == nil)
    #expect(WeekCalendar.joinURL(for: event(in: -30, link: link), now: now) == nil)
    #expect(WeekCalendar.joinURL(for: event(in: 5, link: nil), now: now) == nil)
  }
}
