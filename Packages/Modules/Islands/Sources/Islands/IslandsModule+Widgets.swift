// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

// MARK: - Calendar and clock widgets

extension IslandsModule {
  /// This week's days and today's date tile, without the Island module (DESIGN.md
  /// §2.1.9): one calendar reading for all; a click shows the month.
  func registerCalendarWidgets(_ week: WeekCalendarModel) {
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.week", nameKey: "Week", symbol: "calendar", sizes: [.wide, TopStripLayout.clocksRow],
        moduleID: context.moduleID),
      in: context.resources
    ) { WeekWidget(size: $0, model: week) }
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.today", nameKey: "Today", symbol: "calendar.day.timeline.left", sizes: [.small, .wide],
        moduleID: context.moduleID),
      in: context.resources
    ) { TodayWidget(size: $0, model: week) }
    // Up Next under the Island module's id, for its layouts (the Overview) with that
    // module off; with it on, its own is used (DESIGN.md §2.1.8). Both offer Join.
    context.widgets.register(
      WidgetDescriptor(
        id: "island.calendar", nameKey: "Up Next", symbol: "calendar", sizes: [.wide, .large],
        moduleID: context.moduleID),
      in: context.resources, fallback: true
    ) { TodayWidget(size: $0, model: week) }
  }

  /// Now Playing under the Island module's id, so layouts that hold it work with that
  /// module off; with it on, its own is used (DESIGN.md §2.1.8).
  func registerNowPlayingWidget() {
    let feed = NowPlayingFeed()
    context.resources.add(.subscription) { feed.stop() }
    context.widgets.register(
      WidgetDescriptor(
        id: "island.media", nameKey: "Now Playing", symbol: "music.note", sizes: [.wide, .small, .large],
        moduleID: context.moduleID),
      in: context.resources, fallback: true
    ) { NowPlayingWidget(size: $0, feed: feed) }
  }

  /// Swivora's clocks (World Clocks, Analog Clock) and DockFix's other faces; a click on
  /// one shows the month, as DockFix's clock does.
  func registerClockWidgets(calendar: WeekCalendarModel) {
    let opens = OpensCalendar(model: calendar)
    let id = context.moduleID
    let settings = context.settings
    let clocks = WorldClocksModel(zones: settings.value(forKey: "worldClocks", moduleID: id))
    clocks.onSave = { zones in try? settings.set(zones, forKey: "worldClocks", moduleID: id) }
    worldClocks = clocks
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.worldclocks", nameKey: "World Clocks", symbol: "globe",
        sizes: [.wide, .small, .large, TopStripLayout.clocksRow],
        moduleID: id),
      in: context.resources
    ) { WorldClocksWidget(size: $0, model: clocks).modifier(opens) }
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.analogclock", nameKey: "Analog Clock", symbol: "clock.circle", sizes: [.small, .large],
        moduleID: id),
      in: context.resources
    ) { AnalogClockWidget(size: $0).modifier(opens) }
    // DockFix's other faces (DESIGN.md §2.1.7).
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.wordclock", nameKey: "Word Clock", symbol: "textformat", sizes: [.small, .wide], moduleID: id),
      in: context.resources
    ) { WordClockWidget(size: $0).modifier(opens) }
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.dotclock", nameKey: "Dot Matrix Clock", symbol: "circle.grid.3x3", sizes: [.wide], moduleID: id),
      in: context.resources
    ) { _ in DotMatrixClockWidget().modifier(opens) }
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.flipclock", nameKey: "Flip Clock", symbol: "rectangle.split.2x1", sizes: [.wide], moduleID: id),
      in: context.resources
    ) { _ in FlipClockWidget().modifier(opens) }
  }
}
