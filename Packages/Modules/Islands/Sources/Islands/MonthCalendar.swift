// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI

/// The month as weeks of days, from the user's first weekday. Pure, so it is tested.
enum MonthDays {
  /// Whole weeks covering the month holding `date`: days of the months before and after
  /// fill the first and the last week.
  static func weeks(of date: Date, calendar: Calendar) -> [[Date]] {
    guard let month = calendar.dateInterval(of: .month, for: date),
      var start = calendar.dateInterval(of: .weekOfYear, for: month.start)?.start
    else { return [] }
    var weeks: [[Date]] = []
    while start < month.end, weeks.count < 6 {
      weeks.append((0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) })
      guard let next = calendar.date(byAdding: .day, value: 7, to: start) else { break }
      start = next
    }
    return weeks
  }

  /// The events that touch `day`: all-day ones first, then by start. One that ends
  /// exactly at midnight is not on the next day.
  static func events(_ events: [WeekCalendar.Event], on day: Date, calendar: Calendar) -> [WeekCalendar.Event] {
    let start = calendar.startOfDay(for: day)
    let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(24 * 3600)
    return events.filter { $0.start < end && max($0.end, $0.start.addingTimeInterval(1)) > start }
      .sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.title) < ($1.isAllDay ? 0 : 1, $1.start, $1.title) }
  }

  /// The day chosen on arriving at a month: today in today's month, else its first day.
  static func selection(in month: Date, now: Date, calendar: Calendar) -> Date {
    if calendar.isDate(month, equalTo: now, toGranularity: .month) { return now }
    return calendar.dateInterval(of: .month, for: month)?.start ?? month
  }

  /// The days that have at least one event.
  static func busyDays(_ events: [WeekCalendar.Event], in days: [Date], calendar: Calendar) -> Set<Date> {
    Set(days.filter { !self.events(events, on: $0, calendar: calendar).isEmpty })
  }
}

/// Opens Apple's Calendar, where a calendar widget sends the user when its host cannot
/// show the month (`showWidgetDetail` is nil) and from the month's "Calendar" button.
enum CalendarApp {
  static let bundleID = "com.apple.iCal"

  static func open() {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
  }
}

/// A click on a clock or a date shows the month, as DockFix's clock does: inside the
/// edge island, under the strip's widgets or in a popover over the Dock's tile (where a
/// second click closes it), or Calendar where the host has no room for it. A drag that
/// starts on a dock widget ends the press with a release far outside every control
/// (`DockPanel.cancelPress`), so it does not click.
struct OpensCalendar: ViewModifier {
  let model: WeekCalendarModel
  @Environment(\.showWidgetDetail) private var showDetail

  func body(content: Content) -> some View {
    // A button, not a tap gesture: in the island's panel, which does not take the focus,
    // a tap gesture missed the first click (23 Dec 2026).
    Button(action: open) {
      content.contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(Text("Show Calendar"))
  }

  private func open() {
    MonthCalendarView.show(model, on: Date(), in: showDetail)
  }
}

/// DockFix's calendar in an edge island, the strip or the Dock: the month with arrows,
/// a dot under the days with events, the chosen day's events, and Calendar. It reads
/// through the Week widget's model, under the same rules (no prompt; nothing without
/// access).
struct MonthCalendarView: View {
  let model: WeekCalendarModel
  @State private var month: Date
  @State private var selected: Date
  @State private var monthEvents: [WeekCalendar.Event] = []
  @Environment(\.widgetDetailIsWide) private var isWide
  private let calendar = Calendar.current

  /// Opens on `day`'s month with `day` chosen: today, or the day clicked in the Week widget.
  init(model: WeekCalendarModel, day: Date = Date()) {
    self.model = model
    _month = State(initialValue: day)
    _selected = State(initialValue: day)
  }

  /// The month on `day` where the widget's host has room for it, otherwise Calendar.
  static func show(_ model: WeekCalendarModel, on day: Date, in showDetail: ((AnyView) -> Void)?) {
    if let showDetail {
      showDetail(AnyView(MonthCalendarView(model: model, day: day)))
    } else {
      CalendarApp.open()
    }
  }

  private struct Reading: Equatable {
    var month: Date
    var revision: Int
  }

  var body: some View {
    let weeks = MonthDays.weeks(of: month, calendar: calendar)
    TimelineView(.everyMinute) { context in
      if isWide {
        HStack(alignment: .top, spacing: 16) {
          VStack(alignment: .leading, spacing: 8) {
            header
            grid(weeks, now: context.date)
          }
          .frame(width: 210)
          VStack(alignment: .leading, spacing: 8) {
            dayEvents(now: context.date)
            if model.hasAccess { QuickEventField(model: model, day: selected) }
            calendarButton
          }
        }
      } else {
        VStack(alignment: .leading, spacing: 8) {
          header
          grid(weeks, now: context.date)
          Divider().opacity(0.5)
          dayEvents(now: context.date)
          if model.hasAccess { QuickEventField(model: model, day: selected) }
          calendarButton
        }
      }
    }
    .onAppear { model.widgetAppeared() }
    .onDisappear { model.widgetDisappeared() }
    .task(id: Reading(month: month, revision: model.revision)) {
      guard let first = weeks.first?.first, let last = weeks.last?.last,
        let end = calendar.date(byAdding: .day, value: 1, to: last)
      else { return }
      let events = await model.events(in: DateInterval(start: first, end: end))
      if !Task.isCancelled { monthEvents = events }
    }
  }

  private var calendarButton: some View {
    Button(action: CalendarApp.open) {
      Label("Calendar", systemImage: "arrow.up.right")
        .font(.system(size: 11, weight: .semibold))
        .labelStyle(TrailingIcon())
    }
    .buttonStyle(.plain)
    .foregroundStyle(CalendarTint.accent)
  }

  private var header: some View {
    HStack(spacing: 2) {
      // The title brings back today's month.
      Button {
        month = Date()
        selected = Date()
      } label: {
        Text(month, format: .dateTime.month(.wide).year())
          .font(.system(size: 12, weight: .semibold))
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      .buttonStyle(.plain)
      .help(Text("Today"))
      Spacer(minLength: 0)
      arrow("chevron.left", label: "Previous Month", by: -1)
      arrow("chevron.right", label: "Next Month", by: 1)
    }
  }

  private func arrow(_ symbol: String, label: LocalizedStringKey, by months: Int) -> some View {
    Button {
      guard let next = calendar.date(byAdding: .month, value: months, to: month) else { return }
      month = next
      // The chosen day follows: today in this month, otherwise the first of the month.
      selected = MonthDays.selection(in: next, now: Date(), calendar: calendar)
    } label: {
      Image(systemName: symbol)
        .font(.system(size: 10, weight: .bold))
        .frame(width: 22, height: 22)
        .background(.white.opacity(0.1), in: Circle())
    }
    .buttonStyle(.plain)
    .help(Text(label))
    .accessibilityLabel(Text(label))
  }

  private func grid(_ weeks: [[Date]], now: Date) -> some View {
    let busy = MonthDays.busyDays(monthEvents, in: weeks.flatMap { $0 }, calendar: calendar)
    let symbols = calendar.veryShortStandaloneWeekdaySymbols
    let first = calendar.firstWeekday - 1
    return VStack(spacing: 2) {
      HStack(spacing: 0) {
        ForEach(0..<7, id: \.self) { offset in
          Text(verbatim: symbols[(first + offset) % 7])
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
        }
      }
      ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
        HStack(spacing: 0) {
          ForEach(week, id: \.self) { day in
            dayCell(day, isBusy: busy.contains(day), now: now)
          }
        }
      }
    }
  }

  private func dayCell(_ day: Date, isBusy: Bool, now: Date) -> some View {
    let inMonth = calendar.isDate(day, equalTo: month, toGranularity: .month)
    let isToday = calendar.isDate(day, inSameDayAs: now)
    let isSelected = calendar.isDate(day, inSameDayAs: selected)
    return Button {
      selected = day
    } label: {
      VStack(spacing: 1) {
        Text(verbatim: "\(calendar.component(.day, from: day))")
          .font(.system(size: 10, weight: isToday ? .bold : .medium, design: .rounded))
          .monospacedDigit()
          .foregroundStyle(isToday ? Color.white : inMonth ? Color.primary : Color.secondary.opacity(0.6))
          .frame(width: 19, height: 19)
          .background {
            if isToday {
              Circle().fill(CalendarTint.accent)
            } else if isSelected {
              Circle().fill(.white.opacity(0.18))
            }
          }
        Circle()
          .fill(isBusy ? Color.secondary : .clear)
          .frame(width: 3, height: 3)
      }
      .frame(maxWidth: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).day().month(.wide)))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private func dayEvents(now: Date) -> some View {
    let isToday = calendar.isDate(selected, inSameDayAs: now)
    let events = MonthDays.events(monthEvents, on: selected, calendar: calendar)
    // Times on another day read as that day's, not as "Fri 9:00".
    let reference = isToday ? now : calendar.startOfDay(for: selected)
    return VStack(alignment: .leading, spacing: 4) {
      Group {
        if isToday {
          Text("Today")
        } else {
          Text(selected, format: .dateTime.weekday(.wide).day())
        }
      }
      .font(.caption2.weight(.semibold))
      .foregroundStyle(.secondary)
      if model.lacksAccess {
        Text("No calendar access")
          .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      } else if events.isEmpty {
        Text("No events").font(.caption2).foregroundStyle(.secondary)
      } else {
        FittingVStack(spacing: 4) {
          ForEach(events) { event in
            UpcomingEventRow(
              title: event.title, start: event.start, now: reference, isAllDay: event.isAllDay, titleLines: 2,
              join: WeekCalendar.joinURL(for: event, now: now).map { url in { _ = NSWorkspace.shared.open(url) } })
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .clipped()
  }
}

/// "Calendar ↗": the arrow after the title.
private struct TrailingIcon: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 3) {
      configuration.title
      configuration.icon.font(.system(size: 9, weight: .bold))
    }
  }
}
