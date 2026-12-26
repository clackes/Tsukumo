// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import EventKit
import ModuleKit

/// Next calendar event, reduced to what the island shows.
struct UpcomingEvent: Equatable, Sendable, Identifiable {
  let id: String
  var title: String
  var start: Date
  var end: Date
  /// Meeting link (Meet, Zoom, Teams), if the event contains one.
  var joinURL: URL?
}

/// What the calendar source reports: the next event for the notch, the coming ones and
/// today's count for the Up Next widget (Swivora's date tile, DESIGN.md §2.1.8).
struct CalendarSnapshot: Equatable, Sendable {
  var next: UpcomingEvent?
  var upcoming: [UpcomingEvent] = []
  var eventsToday = 0
}

enum CalendarAccess: Sendable {
  case granted, denied, notDetermined
}

enum CalendarLogic {
  /// The "in N min" activity starts at this distance from the start, by default.
  static let announceLead: TimeInterval = 5 * 60
  /// The distances offered, in minutes, as NotchNook's countdown before an event.
  static let leadMinutes = [5, 10, 15, 30, 60]
  /// An event stays "the next one" for a while after it starts, so "Join" is still useful.
  static let graceAfterStart: TimeInterval = 10 * 60
  static let lookAhead: TimeInterval = 7 * 24 * 3600

  /// First recognized meeting link (ModuleKit's `MeetingLink`: Meet, Zoom, Teams, Webex).
  static func joinURL(in texts: [String?]) -> URL? {
    MeetingLink.url(in: texts)
  }

  /// The first event not yet finished and started recently or not yet started.
  static func next(from events: [UpcomingEvent], now: Date) -> UpcomingEvent? {
    events
      .filter { $0.end > now && $0.start.addingTimeInterval(graceAfterStart) > now }
      .min { $0.start < $1.start }
  }

  /// Events not finished yet, soonest first.
  static func upcoming(from events: [UpcomingEvent], now: Date, limit: Int = 6) -> [UpcomingEvent] {
    Array(events.filter { $0.end > now }.sorted { $0.start < $1.start }.prefix(limit))
  }

  /// Events that start today, finished or not.
  static func eventsToday(in events: [UpcomingEvent], now: Date, calendar: Calendar) -> Int {
    events.filter { calendar.isDate($0.start, inSameDayAs: now) }.count
  }

  /// When to recompute: at the announcement, at the start and at the end of the grace period.
  /// With no events a daily check is enough; changes arrive from `EKEventStoreChanged`.
  static func nextRefresh(for event: UpcomingEvent?, now: Date, lead: TimeInterval = announceLead) -> Date {
    let fallback = now.addingTimeInterval(24 * 3600)
    guard let event else { return fallback }
    let boundaries = [
      event.start.addingTimeInterval(-lead),
      event.start,
      min(event.end, event.start.addingTimeInterval(graceAfterStart)),
    ]
    return min(boundaries.first { $0 > now } ?? fallback, fallback)
  }

  /// Minutes to the start, only inside the announcement window.
  static func minutesUntilStart(of event: UpcomingEvent, now: Date, lead: TimeInterval = announceLead) -> Int? {
    let remaining = event.start.timeIntervalSince(now)
    guard remaining > 0, remaining <= lead + 1 else { return nil }
    return max(1, Int((remaining / 60).rounded()))
  }
}

/// Reads the next event from EventKit. No polling: `EKEventStoreChanged`
/// plus a single one-shot task until the next boundary (DESIGN.md §2.1).
@MainActor
final class CalendarSource {
  private let resources: ResourceBag
  private let onChange: (CalendarSnapshot) -> Void
  private var store: EKEventStore?
  private var tokens: [ResourceBag.Token] = []
  private var refreshToken: ResourceBag.Token?
  private var reading: Task<Void, Never>?
  /// How long before an event it is announced: the next read is planned for then.
  var lead = CalendarLogic.announceLead {
    didSet { if lead != oldValue { refresh() } }
  }

  static var access: CalendarAccess {
    switch EKEventStore.authorizationStatus(for: .event) {
    case .fullAccess: .granted
    case .notDetermined: .notDetermined
    default: .denied
    }
  }

  init(resources: ResourceBag, onChange: @escaping (CalendarSnapshot) -> Void) {
    self.resources = resources
    self.onChange = onChange
  }

  /// Does nothing until access is granted: no prompt starts from here.
  func start() {
    guard store == nil, Self.access == .granted else { return }
    let store = EKEventStore()
    self.store = store
    let workspace = NSWorkspace.shared.notificationCenter
    tokens = [
      resources.addObserver(.EKEventStoreChanged, object: store) { [weak self] in self?.refresh() },
      resources.addObserver(NSWorkspace.didWakeNotification, center: workspace) { [weak self] in self?.refresh() },
    ]
    refresh()
  }

  func stop() {
    for token in tokens { resources.cancel(token) }
    tokens = []
    if let refreshToken { resources.cancel(refreshToken) }
    refreshToken = nil
    reading?.cancel()
    reading = nil
    store = nil
  }

  func refresh() {
    guard let store else { return }
    let now = Date()
    let calendar = Calendar.current
    let dayStart = calendar.startOfDay(for: now)
    // From midnight: today's count includes the morning's events.
    let interval = DateInterval(
      start: min(dayStart, now.addingTimeInterval(-CalendarLogic.graceAfterStart)),
      end: now.addingTimeInterval(CalendarLogic.lookAhead))
    // The store answers any thread; EventKit does not say so to the compiler.
    nonisolated(unsafe) let shared = store
    reading?.cancel()
    reading = Task { [weak self] in
      let events = await Self.read(interval, from: shared)
      guard !Task.isCancelled else { return }
      self?.report(events, now: now, dayStart: dayStart, calendar: calendar)
    }
  }

  /// EventKit keeps its caller waiting: off the main thread, where it stopped the island.
  @concurrent private static func read(_ interval: DateInterval, from store: EKEventStore) async -> [UpcomingEvent] {
    let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
    return store.events(matching: predicate).filter { !$0.isAllDay && $0.status != .canceled }.map { event in
      UpcomingEvent(
        id: "\(event.calendarItemIdentifier)-\(event.startDate.timeIntervalSince1970)",
        title: event.title ?? "",
        start: event.startDate,
        end: event.endDate,
        joinURL: CalendarLogic.joinURL(in: [event.url?.absoluteString, event.location, event.notes])
      )
    }
  }

  private func report(_ events: [UpcomingEvent], now: Date, dayStart: Date, calendar: Calendar) {
    let next = CalendarLogic.next(from: events, now: now)
    let upcoming = CalendarLogic.upcoming(from: events, now: now)
    // Also when a listed event ends and at midnight (a new day, a new count).
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? now.addingTimeInterval(24 * 3600)
    let firstEnd = upcoming.map(\.end).filter { $0 > now }.min() ?? tomorrow
    schedule(at: min(CalendarLogic.nextRefresh(for: next, now: now, lead: lead), firstEnd, tomorrow), from: now)
    onChange(
      CalendarSnapshot(
        next: next, upcoming: upcoming,
        eventsToday: CalendarLogic.eventsToday(in: events, now: now, calendar: calendar)))
  }

  private func schedule(at date: Date, from now: Date) {
    if let refreshToken { resources.cancel(refreshToken) }
    let delay = max(1, date.timeIntervalSince(now))
    let task = Task { [weak self] in
      try? await Task.sleep(for: .seconds(delay), tolerance: .seconds(max(1, min(delay / 10, 60))))
      guard !Task.isCancelled else { return }
      self?.refresh()
    }
    refreshToken = resources.addTask(task)
  }
}
