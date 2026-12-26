// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import SwiftUI

/// Swivora's date tile without the Island module (DESIGN.md §2.1.9). 1×1 as the first
/// tile of Swivora's strip: the weekday in red, the day, and today's next event or "No
/// Events Today". 2×1 as Up Next: the red tile with the date and the day's count beside
/// the coming events; 2×2 with a square tile and up to five events (Up Next's sizes,
/// whose id it also serves with the Island module off). It reads through the Week
/// widget's model, under the same rules.
struct TodayWidget: View {
  let size: WidgetSize
  let model: WeekCalendarModel
  @Environment(\.showWidgetDetail) private var showDetail

  var body: some View {
    // The date and the list change with the minute: one redraw a minute, only on screen.
    // The date opens the month on today, an event on its day (23 Dec 2026); no button
    // holds another.
    TimelineView(.everyMinute) { context in
      if size.columns > 1 {
        HStack(alignment: .top, spacing: 8) {
          opens(on: context.date) {
            CalendarDateTile(
              now: context.date, eventsToday: model.hasAccess ? eventsToday : nil, isSquare: size.rows > 1)
          }
          upcoming(now: context.date)
            // The column's empty room and its titles open today, behind the events.
            .background { opens(on: context.date) { Color.clear } }
        }
      } else {
        opens(on: context.date) { tile(now: context.date) }
      }
    }
    .modifier(WidgetSurface())
    .onAppear { model.widgetAppeared() }
    .onDisappear { model.widgetDisappeared() }
  }

  private var eventsToday: Int { model.days.first(where: \.isToday)?.events ?? 0 }

  private func opens(on day: Date, @ViewBuilder _ label: () -> some View) -> some View {
    Button {
      MonthCalendarView.show(model, on: day, in: showDetail)
    } label: {
      label().contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(Text("Show Calendar"))
  }

  private func tile(now: Date) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(now.formatted(.dateTime.weekday(.wide)).uppercased())
        .font(.system(size: 8.5, weight: .bold))
        .foregroundStyle(CalendarTint.accent)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Text(now, format: .dateTime.day())
        .font(.system(size: 22, weight: .medium, design: .rounded))
        .monospacedDigit()
      Spacer(minLength: 0)
      // Two short lines: "No Events Today" in one was cut in a 1×1 cell.
      nextToday(now: now)
        .font(.system(size: 8))
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private func nextToday(now: Date) -> some View {
    if model.lacksAccess {
      Text("No calendar access").foregroundStyle(.secondary)
    } else if let next = WeekCalendar.restOfToday(model.events, now: now, calendar: .current).first {
      HStack(alignment: .top, spacing: 3) {
        Capsule().fill(CalendarTint.accent).frame(width: 2)
        VStack(alignment: .leading, spacing: 0) {
          Text(verbatim: next.title.isEmpty ? "—" : next.title).fontWeight(.semibold).lineLimit(1)
          Text(verbatim: CalendarTint.when(next.start, now: now, isAllDay: next.isAllDay))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
    } else {
      Text("No Events Today").foregroundStyle(.secondary)
    }
  }

  @ViewBuilder private func upcoming(now: Date) -> some View {
    let coming = WeekCalendar.upcoming(model.events, now: now, calendar: .current)
    Group {
      if size.rows > 1 {
        list(coming, now: now, count: 5, titleLines: 2)
      } else {
        // Two events when they fit (they ran 13 pt out of the tile before 23 Dec 2026),
        // otherwise the next one with room for its whole title.
        ViewThatFits(in: .vertical) {
          list(coming, now: now, count: 2, titleLines: coming.count == 1 ? 2 : 1)
          list(coming, now: now, count: 1, titleLines: 2)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .clipped()
  }

  /// As many of the first `count` events as fit whole.
  private func list(_ coming: [WeekCalendar.Event], now: Date, count: Int, titleLines: Int) -> some View {
    FittingVStack(spacing: 4) {
      Text("Upcoming").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        .allowsHitTesting(false)
      if model.lacksAccess {
        Text("No calendar access")
          .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          .allowsHitTesting(false)
      } else if coming.isEmpty {
        Text("No events in the next 7 days.")
          .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          .allowsHitTesting(false)
      } else {
        ForEach(coming.prefix(count)) { event in
          // A meeting about to start offers Join instead of opening its day: no button
          // holds another.
          if let url = WeekCalendar.joinURL(for: event, now: now) {
            UpcomingEventRow(
              title: event.title, start: event.start, now: now, isAllDay: event.isAllDay, titleLines: titleLines,
              join: { _ = NSWorkspace.shared.open(url) })
          } else {
            opens(on: event.start) {
              UpcomingEventRow(
                title: event.title, start: event.start, now: now, isAllDay: event.isAllDay, titleLines: titleLines)
            }
          }
        }
      }
    }
  }
}
