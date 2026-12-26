// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import MediaKit
import ModuleKit
import SwiftUI

/// Now Playing as on Swivora's Overview page (DESIGN.md §2.1.8), drawn by the shared
/// `NowPlayingTile` with the island's artwork (Music's, when artwork is on).
struct NowPlayingWidget: View {
  let model: IslandModel
  let actions: IslandActions
  let size: WidgetSize

  var body: some View {
    NowPlayingTile(
      media: model.media, artwork: model.artwork, canSendCommands: model.canSendCommands, size: size,
      lastPlayed: MediaCenter.shared.lastPlayed,
      send: actions.send)
  }
}

/// Up Next as on Swivora's Overview page: a red tile with today's date and how many
/// events it has (shown even without calendar access: the date needs none), beside the
/// coming events.
struct UpNextWidget: View {
  let model: IslandModel
  let size: WidgetSize

  var body: some View {
    // The date changes at midnight: one redraw a minute, only while on screen.
    TimelineView(.everyMinute) { context in
      HStack(alignment: .top, spacing: 8) {
        dateTile(context.date)
        upcoming(now: context.date)
      }
    }
    .modifier(WidgetSurface())
  }

  private var hasAccess: Bool { model.calendarEnabled && model.calendarAccess == .granted }

  private func dateTile(_ now: Date) -> some View {
    CalendarDateTile(now: now, eventsToday: hasAccess ? model.eventsToday : nil, isSquare: size.rows > 1)
  }

  @ViewBuilder private func upcoming(now: Date) -> some View {
    Group {
      if size.rows > 1 {
        list(now: now, count: 5, titleLines: 2)
      } else {
        // Two events when they fit (they ran 13 pt out of the tile before 23 Dec 2026),
        // otherwise the next one with room for its whole title.
        ViewThatFits(in: .vertical) {
          list(now: now, count: 2, titleLines: model.upcomingEvents.count == 1 ? 2 : 1)
          list(now: now, count: 1, titleLines: 2)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .clipped()
  }

  /// As many of the first `count` events as fit whole.
  private func list(now: Date, count: Int, titleLines: Int) -> some View {
    FittingVStack(spacing: 4) {
      Text("Upcoming").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
      if !hasAccess {
        Text("Turn on Calendar in Island settings.")
          .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      } else if model.upcomingEvents.isEmpty {
        Text("No events in the next 7 days.")
          .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      } else {
        ForEach(model.upcomingEvents.prefix(count)) { event in
          let joinURL = size.rows > 1 && event.id == model.nextEvent?.id ? event.joinURL : nil
          UpcomingEventRow(
            title: event.title, start: event.start, now: now, titleLines: titleLines,
            join: joinURL.map { url in { _ = NSWorkspace.shared.open(url) } })
        }
      }
    }
  }
}
