// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// DockFix's scheduled profiles: a profile comes in at its time, on its days, once.
@Suite("Profiles on a schedule")
struct DockScheduleTests {
  private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
    calendar.locale = Locale(identifier: "en_US")
    calendar.firstWeekday = 2
    return calendar
  }()

  /// December 2026: the 23rd is a Wednesday.
  private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? .distantPast
  }

  private struct Fixture {
    var profiles = DockProfiles()
    let main: UUID
    let work: UUID

    init() {
      profiles.add(name: "Work", items: [], settings: DockSettings())
      main = profiles.list[0].id
      work = profiles.list[1].id
    }

    var times: [DockProfileTime] {
      [
        DockProfileTime(profile: work, minute: 9 * 60, weekdays: DockSchedule.weekdays),
        DockProfileTime(profile: main, minute: 18 * 60),
      ]
    }
  }

  @Test("the latest time that came and the next one, by weekday")
  func latestAndNext() {
    let times = Fixture().times
    #expect(DockSchedule.latest(times, atOrBefore: date(23, 10), calendar: calendar)?.date == date(23, 9))
    #expect(DockSchedule.next(times, after: date(23, 10), calendar: calendar) == date(23, 18))
    // Saturday: no 9:00, so Friday's 18:00 is the latest.
    #expect(DockSchedule.latest(times, atOrBefore: date(26, 10), calendar: calendar)?.date == date(25, 18))
    #expect(DockSchedule.next(times, after: date(28, 8), calendar: calendar) == date(28, 9))
    #expect(DockSchedule.next([], after: date(28, 8), calendar: calendar) == nil)
  }

  @Test("a time switches once; a dock chosen by hand stays until the next time")
  func switchesOnce() {
    var fixture = Fixture()
    fixture.profiles.setSchedule(fixture.times, now: date(23, 10))
    // An edit never switches by itself: 9:00 today came before it.
    #expect(fixture.profiles.profile(forTimeAt: date(23, 17, 59), calendar: calendar) == nil)
    #expect(fixture.profiles.profile(forTimeAt: date(23, 18), calendar: calendar) == fixture.main)
    fixture.profiles.active = fixture.main
    fixture.profiles.active = fixture.work
    #expect(fixture.profiles.profile(forTimeAt: date(23, 20), calendar: calendar) == nil)
    // Thursday 9:00 asks for the dock already in use: nothing to do.
    #expect(fixture.profiles.profile(forTimeAt: date(24, 9), calendar: calendar) == nil)
    // Tsukumo was off at 18:00: the time comes at the next check.
    #expect(fixture.profiles.profile(forTimeAt: date(24, 18, 30), calendar: calendar) == fixture.main)
  }

  @Test("a deleted profile takes its times along; saved times keep known profiles only")
  func removalAndDecoding() throws {
    var fixture = Fixture()
    fixture.profiles.add(name: "Home", items: [], settings: DockSettings())
    fixture.profiles.setSchedule(fixture.times, now: date(23, 10))
    fixture.profiles.remove(fixture.work)
    #expect(fixture.profiles.schedule.map(\.profile) == [fixture.main])
    fixture.profiles.schedule.append(DockProfileTime(profile: UUID(), minute: 60))
    let data = try JSONEncoder().encode(fixture.profiles)
    let decoded = try JSONDecoder().decode(DockProfiles.self, from: data)
    #expect(decoded.schedule.map(\.profile) == [fixture.main])
    #expect(decoded.scheduleApplied == date(23, 10))
    var two = Fixture()
    two.profiles.setSchedule(two.times, now: date(23, 10))
    two.profiles.active = two.main
    two.profiles.remove(two.work)
    #expect(two.profiles.schedule.isEmpty)
  }

  @Test("the days' names and turning days on and off")
  func days() {
    #expect(DockSchedule.daysLabel([], calendar: calendar) == "Every Day")
    #expect(DockSchedule.daysLabel(DockSchedule.weekdays, calendar: calendar) == "Weekdays")
    #expect(DockSchedule.daysLabel(DockSchedule.weekend, calendar: calendar) == "Weekends")
    #expect(DockSchedule.daysLabel([2, 4, 6], calendar: calendar) == "Mon, Wed, Fri")
    #expect(DockSchedule.daysLabel([1, 2], calendar: calendar) == "Mon, Sun")
    #expect(DockSchedule.order(calendar) == [2, 3, 4, 5, 6, 7, 1])
    #expect(DockSchedule.toggling(3, on: false, in: []) == [1, 2, 4, 5, 6, 7])
    #expect(DockSchedule.toggling(3, on: true, in: [1, 2, 4, 5, 6, 7]) == [])
    #expect(DockSchedule.toggling(2, on: false, in: [2]) == [2])
  }
}
