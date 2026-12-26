// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// A time of day when a profile comes in by itself, on some days of the week
/// (DockFix's scheduled profiles).
struct DockProfileTime: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var profile: UUID
  /// Minutes after midnight, 0 to 1439.
  var minute: Int
  /// The days it comes in, as Calendar's weekdays (1 Sunday … 7 Saturday); every day
  /// when empty.
  var weekdays: Set<Int> = []
}

/// When the times come. Pure, so it is tested.
enum DockSchedule {
  static let weekdays: Set<Int> = [2, 3, 4, 5, 6]
  static let weekend: Set<Int> = [1, 7]

  /// The latest moment, at or before `date`, when one of `times` came (looking back
  /// eight days), and which time it was.
  static func latest(
    _ times: [DockProfileTime], atOrBefore date: Date, calendar: Calendar
  ) -> (time: DockProfileTime, date: Date)? {
    occurrences(times, around: date, calendar: calendar).filter { $0.date <= date }.max { $0.date < $1.date }
  }

  /// The first moment after `date` when one of `times` comes.
  static func next(_ times: [DockProfileTime], after date: Date, calendar: Calendar) -> Date? {
    occurrences(times, around: date, calendar: calendar).map(\.date).filter { $0 > date }.min()
  }

  private static func occurrences(
    _ times: [DockProfileTime], around date: Date, calendar: Calendar
  ) -> [(time: DockProfileTime, date: Date)] {
    guard !times.isEmpty else { return [] }
    let today = calendar.startOfDay(for: date)
    var result: [(time: DockProfileTime, date: Date)] = []
    for offset in -8...8 {
      guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
      let weekday = calendar.component(.weekday, from: day)
      for time in times where time.weekdays.isEmpty || time.weekdays.contains(weekday) {
        let minute = min(max(time.minute, 0), 24 * 60 - 1)
        guard let moment = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day)
        else { continue }
        result.append((time, moment))
      }
    }
    return result
  }

  /// "Every Day", "Weekdays", "Weekends", or the days' short names in the week's order.
  static func daysLabel(_ days: Set<Int>, calendar: Calendar) -> String {
    switch days {
    case [], Set(1...7): return String(localized: "Every Day")
    case weekdays: return String(localized: "Weekdays")
    case weekend: return String(localized: "Weekends")
    default:
      return order(calendar).filter(days.contains).map { calendar.shortWeekdaySymbols[$0 - 1] }
        .joined(separator: ", ")
    }
  }

  /// The days after one is turned on or off; every day is the empty set, and the last
  /// day cannot be turned off.
  static func toggling(_ day: Int, on: Bool, in days: Set<Int>) -> Set<Int> {
    var result = days.isEmpty ? Set(1...7) : days
    if on { result.insert(day) } else { result.remove(day) }
    if result.isEmpty { return days }
    return result == Set(1...7) ? [] : result
  }

  /// The weekdays from the user's first day of the week.
  static func order(_ calendar: Calendar) -> [Int] {
    (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
  }
}

/// Waits for the next time, one sleep at a time; nothing runs between times.
@MainActor
final class DockProfileScheduler {
  private var task: Task<Void, Never>?

  func wait(until date: Date?, then action: @escaping @MainActor () -> Void) {
    task?.cancel()
    task = nil
    guard let date else { return }
    task = Task { @MainActor in
      try? await Task.sleep(for: .seconds(max(1, date.timeIntervalSinceNow + 0.5)), tolerance: .seconds(1))
      guard !Task.isCancelled else { return }
      action()
    }
  }

  func stop() {
    task?.cancel()
    task = nil
  }
}
