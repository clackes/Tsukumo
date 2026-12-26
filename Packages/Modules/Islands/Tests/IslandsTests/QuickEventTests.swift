// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

/// Events typed in plain words: the date found on the Mac, the rest as the title.
@Suite("Quick event")
struct QuickEventTests {
  private let calendar = Calendar.current
  private var day: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 9)) ?? Date() }

  @Test("words without a date: all day on the chosen day")
  func noDate() throws {
    let event = try #require(QuickEvent.parse("Pay the rent", day: day))
    #expect(event.title == "Pay the rent")
    #expect(event.isAllDay)
    #expect(event.start == calendar.startOfDay(for: day))
    #expect(event.end == calendar.date(byAdding: .day, value: 1, to: event.start))
  }

  @Test("a time: an hour from then, the little words dropped from the title")
  func withTime() throws {
    let event = try #require(QuickEvent.parse("Lunch with Sam on December 30, 2026 at 1:00 PM", day: day))
    #expect(event.title == "Lunch with Sam")
    #expect(!event.isAllDay)
    let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: event.start)
    #expect(parts.month == 12 && parts.day == 30 && parts.hour == 13 && parts.minute == 0)
    #expect(event.end.timeIntervalSince(event.start) == QuickEvent.defaultLength)
  }

  @Test("a day without a time: all day on that day")
  func dayOnly() throws {
    let event = try #require(QuickEvent.parse("Dentist on December 30, 2026", day: day))
    #expect(event.isAllDay)
    #expect(event.title == "Dentist")
    #expect(calendar.component(.day, from: event.start) == 30)
  }

  @Test("blank text, or a date with nothing else, adds nothing")
  func nothing() {
    #expect(QuickEvent.parse("   ", day: day) == nil)
    #expect(QuickEvent.parse("December 30, 2026 at 1:00 PM", day: day) == nil)
  }

  @Test("what counts as a time")
  func times() {
    #expect(QuickEvent.hasTime("tomorrow at 1pm"))
    #expect(QuickEvent.hasTime("13:00"))
    #expect(QuickEvent.hasTime("at noon"))
    #expect(QuickEvent.hasTime("domani alle 13"))
    #expect(!QuickEvent.hasTime("tomorrow"))
    #expect(!QuickEvent.hasTime("December 30, 2026"))
  }
}
