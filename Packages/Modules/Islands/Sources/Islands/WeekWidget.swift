// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import EventKit
import ModuleKit
import Observation
import SwiftUI

/// The days of this week and how many events each has. Pure, so it is tested.
enum WeekCalendar {
  struct Day: Equatable, Sendable {
    var date: Date
    var events: Int
    var isToday: Bool
  }

  struct Event: Equatable, Sendable, Identifiable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay = false
    /// Its meeting link (Meet, Zoom, Teams, Webex), if it has one.
    var joinURL: URL?
  }

  /// "Join" comes this long before a meeting starts, and stays until it ends.
  static let joinLead: TimeInterval = 60 * 60

  /// The link a row offers as "Join" at `now`: the meeting under way or starting within
  /// `joinLead`.
  static func joinURL(for event: Event, now: Date) -> URL? {
    guard let url = event.joinURL, now < event.end, event.start.timeIntervalSince(now) <= joinLead else { return nil }
    return url
  }

  /// Days ahead the Today widget lists, as Up Next.
  static let horizon = 7

  /// Events not over at `now` that start within `horizon` days, soonest first.
  static func upcoming(_ events: [Event], now: Date, calendar: Calendar) -> [Event] {
    let limit =
      calendar.date(byAdding: .day, value: horizon, to: calendar.startOfDay(for: now))
      ?? now.addingTimeInterval(Double(horizon) * 24 * 3600)
    return events.filter { $0.end > now && $0.start < limit }.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
  }

  /// Today's events still to come or under way: those the 1×1 Today tile names.
  static func restOfToday(_ events: [Event], now: Date, calendar: Calendar) -> [Event] {
    upcoming(events, now: now, calendar: calendar).filter {
      $0.start <= now || calendar.isDate($0.start, inSameDayAs: now)
    }
  }

  /// The seven days of the week holding `date`, from the user's first weekday.
  static func days(containing date: Date, calendar: Calendar) -> [Date] {
    guard let week = calendar.dateInterval(of: .weekOfYear, for: date) else { return [] }
    return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: week.start) }
  }

  /// Events per day: an event counts on every day it touches; one that ends exactly at
  /// midnight does not count on the next day.
  static func week(
    containing now: Date, events: [(start: Date, end: Date)], calendar: Calendar
  ) -> [Day] {
    days(containing: now, calendar: calendar).map { day in
      let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(24 * 3600)
      let count = events.filter { $0.start < end && max($0.end, $0.start.addingTimeInterval(1)) > day }.count
      return Day(date: day, events: count, isToday: calendar.isDate(day, inSameDayAs: now))
    }
  }
}

/// This week's events and the coming ones, read from EventKit only while a Week or Today
/// widget is on screen and only if Tsukumo already has calendar access (no prompt starts
/// here: the Island module asks, when the user turns its calendar on). No polling:
/// `EKEventStoreChanged`, the day changing and waking up; the widgets drop the events
/// that ended at their minute redraw.
@MainActor
@Observable
final class WeekCalendarModel {
  private(set) var days: [WeekCalendar.Day] = []
  /// Events not over at the last reading, soonest first, up to `WeekCalendar.horizon` days.
  private(set) var events: [WeekCalendar.Event] = []
  private(set) var hasAccess = false
  /// False until the first answer: "No calendar access" is not said before.
  private(set) var knowsAccess = false
  var lacksAccess: Bool { knowsAccess && !hasAccess }
  /// Counts readings: the month view, which reads its own range, reads again with it.
  private(set) var revision = 0
  @ObservationIgnored private(set) var store: EKEventStore?
  @ObservationIgnored private var observers: [NSObjectProtocol] = []
  @ObservationIgnored private var viewers = 0
  @ObservationIgnored private var reading: Task<Void, Never>?

  /// A widget appeared: the first one starts reading.
  func widgetAppeared() {
    viewers += 1
    guard viewers == 1 else { return }
    let changed: @Sendable (Notification) -> Void = { [weak self] _ in
      MainActor.assumeIsolated { self?.reload() }
    }
    let workspace = NSWorkspace.shared.notificationCenter
    for (center, name) in [
      (NotificationCenter.default, Notification.Name.NSCalendarDayChanged),
      (workspace, NSWorkspace.didWakeNotification),
    ] {
      observers.append(center.addObserver(forName: name, object: nil, queue: .main, using: changed))
    }
    // Any store: this model's is the only one here that changes on its own.
    observers.append(
      NotificationCenter.default.addObserver(
        forName: .EKEventStoreChanged, object: nil, queue: .main, using: changed))
    reload()
  }

  /// The permission comes from another process: asked off the main thread, as the events.
  @concurrent private static func isAllowed() async -> Bool {
    EKEventStore.authorizationStatus(for: .event) == .fullAccess
  }

  /// The store is kept between appearances: an island opens often, it need not start again.
  private func checkAccess() async {
    let allowed = await Self.isAllowed()
    if allowed != hasAccess { hasAccess = allowed }
    if !knowsAccess { knowsAccess = true }
    if allowed, store == nil { store = EKEventStore() }
  }

  /// The last widget left: nothing is observed any more.
  func widgetDisappeared() {
    viewers = max(0, viewers - 1)
    guard viewers == 0 else { return }
    removeObservers()
  }

  /// The module stops: the store goes too.
  func stop() {
    removeObservers()
    store = nil
    viewers = 0
  }

  private func removeObservers() {
    reading?.cancel()
    reading = nil
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
      NSWorkspace.shared.notificationCenter.removeObserver(observer)
    }
    observers = []
  }

  private func reload() {
    let calendar = Calendar.current
    let now = Date()
    let days = WeekCalendar.days(containing: now, calendar: calendar)
    var interval: DateInterval?
    if let first = days.first, let last = days.last,
      let weekEnd = calendar.date(byAdding: .day, value: 1, to: last),
      let ahead = calendar.date(byAdding: .day, value: WeekCalendar.horizon, to: calendar.startOfDay(for: now))
    {
      // One query for the week and the days Today lists after it.
      interval = DateInterval(start: first, end: max(weekEnd, ahead))
    }
    // The week shows at once, with the events known so far; the query follows.
    if self.days.map(\.date) != days {
      self.days = WeekCalendar.week(containing: now, events: [], calendar: calendar)
    }
    reading?.cancel()
    reading = Task { [weak self] in
      guard let self else { return }
      await self.checkAccess()
      guard !Task.isCancelled else { return }
      let events = if let interval { await self.events(in: interval) } else { [WeekCalendar.Event]() }
      guard !Task.isCancelled else { return }
      let spans = events.map { (start: $0.start, end: $0.end) }
      let week = WeekCalendar.week(containing: now, events: spans, calendar: calendar)
      if week != self.days { self.days = week }
      let coming = WeekCalendar.upcoming(events, now: now, calendar: calendar)
      if coming != self.events { self.events = coming }
      self.revision += 1
    }
  }

  /// The events of a range, read now; none without access.
  func events(in interval: DateInterval) async -> [WeekCalendar.Event] {
    guard hasAccess, let store else { return [] }
    // The store answers any thread; EventKit does not say so to the compiler.
    nonisolated(unsafe) let shared = store
    return await Self.read(interval, from: shared)
  }

  /// EventKit answers from another process and keeps its caller waiting: off the main
  /// thread, or the island stops as it opens.
  @concurrent private static func read(
    _ interval: DateInterval, from store: EKEventStore
  ) async -> [WeekCalendar.Event] {
    let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
    return store.events(matching: predicate).filter { $0.status != .canceled }.map(event)
  }

  private nonisolated static func event(_ event: EKEvent) -> WeekCalendar.Event {
    WeekCalendar.Event(
      id: "\(event.calendarItemIdentifier)@\(event.startDate.timeIntervalSinceReferenceDate)",
      title: event.title ?? "", start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
      joinURL: MeetingLink.url(in: [event.url?.absoluteString, event.location, event.notes]))
  }
}

/// The week as a row of days, today in red, a dot for each event (up to three): the
/// week strip of NotchNook's default Nook, for the edge islands and the strip beside
/// the notch.
struct WeekWidget: View {
  let size: WidgetSize
  let model: WeekCalendarModel
  @Environment(\.showWidgetDetail) private var showDetail

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      if size.columns >= 4, let today = model.days.first(where: \.isToday) {
        // The month's name opens it on today.
        Button {
          open(on: today.date)
        } label: {
          HStack {
            Text(today.date, format: .dateTime.month(.wide).year()).font(.system(size: 10, weight: .semibold))
            Spacer()
            if model.lacksAccess {
              Text("No calendar access").font(.system(size: 9)).foregroundStyle(.secondary)
            }
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text("Show Calendar"))
      }
      // Each day opens the month with that day chosen (23 Dec 2026): a button per day,
      // not one around the widget.
      HStack(spacing: 0) {
        ForEach(model.days, id: \.date) { day in
          Button {
            open(on: day.date)
          } label: {
            DayColumn(day: day, compact: size.columns < 4)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .help(Text("Show Calendar"))
        }
      }
      .frame(maxHeight: .infinity)
    }
    .modifier(WidgetSurface())
    .onAppear { model.widgetAppeared() }
    .onDisappear { model.widgetDisappeared() }
  }

  private func open(on day: Date) {
    MonthCalendarView.show(model, on: day, in: showDetail)
  }
}

private struct DayColumn: View {
  let day: WeekCalendar.Day
  let compact: Bool

  var body: some View {
    VStack(spacing: compact ? 3 : 4) {
      Text(day.date, format: .dateTime.weekday(.narrow))
        .font(.system(size: 9, weight: .semibold))
        .foregroundStyle(day.isToday ? .red : .secondary)
      Text(day.date, format: .dateTime.day())
        .font(.system(size: compact ? 12 : 14, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(day.isToday ? .white : .primary)
        .frame(width: compact ? 20 : 24, height: compact ? 20 : 24)
        .background(day.isToday ? Color.red : .clear, in: Circle())
      HStack(spacing: 2) {
        ForEach(0..<min(day.events, 3), id: \.self) { _ in
          Circle().fill(day.isToday ? Color.red : .white.opacity(0.6)).frame(width: 4, height: 4)
        }
      }
      .frame(height: 4)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(day.date, format: .dateTime.weekday(.wide).day().month(.wide)))
    .accessibilityValue(Text("^[\(day.events) event](inflect: true)"))
  }
}
