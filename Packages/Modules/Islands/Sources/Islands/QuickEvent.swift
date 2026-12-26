// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import EventKit
import Foundation
import SwiftUI

/// An event typed in plain words ("Lunch with Sam tomorrow at 1pm"), as DockFix's clock
/// and NotchNook's "+ New Event" take it. The date is found by `NSDataDetector`, here
/// on the Mac; what is left is the title. Without a date the event is all day on the
/// day chosen in the month; with a day but no time, all day on that day.
struct QuickEvent: Equatable, Sendable {
  var title: String
  var start: Date
  var end: Date
  var isAllDay: Bool

  static let defaultLength: TimeInterval = 60 * 60

  static func parse(_ text: String, day: Date, calendar: Calendar = .current) -> QuickEvent? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    let whole = NSRange(text.startIndex..., in: text)
    let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
    guard let match = detector?.firstMatch(in: text, options: [], range: whole), let date = match.date,
      let range = Range(match.range, in: text)
    else {
      return allDay(title: text, on: day, calendar: calendar)
    }
    let title = Self.title(removing: range, from: text)
    guard !title.isEmpty else { return nil }
    guard Self.hasTime(String(text[range])) else { return allDay(title: title, on: date, calendar: calendar) }
    let length = match.duration > 0 ? match.duration : defaultLength
    return QuickEvent(title: title, start: date, end: date.addingTimeInterval(length), isAllDay: false)
  }

  private static func allDay(title: String, on day: Date, calendar: Calendar) -> QuickEvent? {
    let start = calendar.startOfDay(for: day)
    guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
    return QuickEvent(title: title, start: start, end: end, isAllDay: true)
  }

  /// The words around the date, without the little words that tied them to it.
  static func title(removing range: Range<String.Index>, from text: String) -> String {
    let joiners: Set<String> = ["at", "on", "in", "for", "from", "alle", "il", "di", "per", "a", "@", "-", ","]
    var before = text[..<range.lowerBound].split(separator: " ").map(String.init)
    var after = text[range.upperBound...].split(separator: " ").map(String.init)
    while let last = before.last, joiners.contains(last.lowercased()) { before.removeLast() }
    while let first = after.first, joiners.contains(first.lowercased()) { after.removeFirst() }
    let trimmed = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
    return (before + after).joined(separator: " ").trimmingCharacters(in: trimmed)
  }

  /// Whether the words of the date name a time ("1pm", "13:00", "noon"); a day alone
  /// comes back from the detector at noon, which is not meant.
  static func hasTime(_ words: String) -> Bool {
    let patterns = [
      #"\d{1,2}([:.]\d{2})?\s*(am|pm|a\.m\.|p\.m\.|h)\b"#, #"\b\d{1,2}[:.]\d{2}\b"#,
      #"\b(noon|midnight|mezzogiorno|mezzanotte)\b"#, #"\balle\s+\d"#,
    ]
    return patterns.contains { words.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
  }
}

extension WeekCalendarModel {
  /// Saves the event in the default calendar; nil when there is no access or it fails.
  func add(_ quick: QuickEvent) -> String? {
    guard hasAccess, let store, let target = store.defaultCalendarForNewEvents else { return nil }
    let event = EKEvent(eventStore: store)
    event.calendar = target
    event.title = quick.title
    event.startDate = quick.start
    event.endDate = quick.end
    event.isAllDay = quick.isAllDay
    guard (try? store.save(event, span: .thisEvent)) != nil else { return nil }
    return event.eventIdentifier
  }

  /// "Undo" right after adding.
  func removeEvent(_ identifier: String) {
    guard let store, let event = store.event(withIdentifier: identifier) else { return }
    try? store.remove(event, span: .thisEvent)
  }
}

/// "+ New Event" under the chosen day's events: one line of plain words, Return adds
/// it, and what was understood shows with Undo.
struct QuickEventField: View {
  let model: WeekCalendarModel
  let day: Date
  @State private var text = ""
  @State private var added: (id: String, event: QuickEvent)?

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 4) {
        Image(systemName: "plus")
          .font(.system(size: 9, weight: .bold))
          .foregroundStyle(.secondary)
        TextField("New event", text: $text, prompt: Text("Lunch tomorrow at 1pm"))
          .textFieldStyle(.plain)
          .font(.system(size: 11))
          .onSubmit(add)
      }
      .padding(.horizontal, 6)
      .frame(height: 22)
      .background(.white.opacity(0.1), in: Capsule())
      if let added {
        HStack(spacing: 4) {
          Text(summary(added.event))
            .lineLimit(1)
            .foregroundStyle(.secondary)
          Spacer(minLength: 2)
          Button("Undo") {
            model.removeEvent(added.id)
            self.added = nil
          }
          .buttonStyle(.plain)
          .foregroundStyle(CalendarTint.accent)
        }
        .font(.caption2)
      }
    }
  }

  private func add() {
    guard let quick = QuickEvent.parse(text, day: day), let id = model.add(quick) else { return }
    added = (id, quick)
    text = ""
  }

  private func summary(_ event: QuickEvent) -> String {
    let when =
      event.isAllDay
      ? event.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
      : event.start.formatted(.dateTime.weekday(.abbreviated).day().hour().minute())
    return String(localized: "Added \(event.title), \(when)")
  }
}
