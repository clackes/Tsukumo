// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// Countdown shared by every Timer widget. The only wakeup is a single sleep
/// to the end, cancelled with the module (no ticking timer: the text counts by itself).
@MainActor
@Observable
final class CountdownModel {
  private(set) var end: Date?
  private(set) var remainingWhenPaused: TimeInterval?
  private(set) var lastDuration: TimeInterval = 5 * 60
  /// Called when the countdown reaches zero, after the sound (the notch notice).
  @ObservationIgnored var onFinish: (@MainActor () -> Void)?
  @ObservationIgnored var playsSound = true
  @ObservationIgnored private var finish: Task<Void, Never>?

  var isRunning: Bool { end != nil }

  func start(_ seconds: TimeInterval) {
    lastDuration = seconds
    remainingWhenPaused = nil
    schedule(seconds)
  }

  func pause() {
    guard let end else { return }
    remainingWhenPaused = max(0, end.timeIntervalSinceNow)
    self.end = nil
    finish?.cancel()
  }

  func resume() {
    guard let remainingWhenPaused else { return }
    self.remainingWhenPaused = nil
    schedule(remainingWhenPaused)
  }

  func reset() {
    finish?.cancel()
    end = nil
    remainingWhenPaused = nil
  }

  /// A duration chosen on the ruler. Only while the timer is not running; a paused
  /// countdown is dropped for the new duration.
  func select(_ seconds: TimeInterval) {
    guard end == nil else { return }
    remainingWhenPaused = nil
    lastDuration = max(60, seconds)
  }

  private func schedule(_ seconds: TimeInterval) {
    finish?.cancel()
    end = Date().addingTimeInterval(seconds)
    finish = Task { [weak self] in
      try? await Task.sleep(for: .seconds(seconds))
      guard !Task.isCancelled else { return }
      guard let self else { return }
      self.end = nil
      if self.playsSound { NSSound(named: "Glass")?.play() }
      self.onFinish?()
    }
  }
}

struct ClockWidget: View {
  let size: WidgetSize
  @Environment(\.dockClockStyle) private var style

  var body: some View {
    if size.rows == 1 {
      rowFace
    } else {
      islandFace
    }
  }

  /// One row tall, in the dock and in the islands alike, as DockFix's clock: the time large over "23 WED", centred,
  /// without the title row, which would take a third of a tile one icon tall.
  /// DockFix's clock options (`DockClockStyle`) choose the face and what it shows.
  /// Once a minute, as before; each second only with seconds or the blinking colon.
  @ViewBuilder private var rowFace: some View {
    Group {
      if style.ticksEverySecond {
        TimelineView(.periodic(from: Calendar.current.startOfDay(for: Date()), by: 1)) { dockFace(at: $0.date) }
      } else {
        TimelineView(.everyMinute) { dockFace(at: $0.date) }
      }
    }
    .modifier(WidgetSurface())
  }

  private func dockFace(at date: Date) -> some View {
    VStack(spacing: 2) {
      dockTime(date)
      if let line = Self.dockDate(date, style: style.dateStyle) {
        Text(verbatim: line)
          .font(.system(size: (size.columns > 1 ? 13 : 11) * style.textSize.scale, weight: .medium))
          .tracking(style.dateStyle == .full ? 0 : 1.2)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(date, format: .dateTime.hour().minute().weekday(.wide).day().month(.wide)))
  }

  @ViewBuilder private func dockTime(_ date: Date) -> some View {
    switch style.face {
    case .digital:
      Self.colonText(style.time(date), lit: style.colonLit(at: date))
        .font(.system(size: (size.columns > 1 ? 34 : 24) * style.textSize.scale, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    case .dotMatrix:
      let digits = ClockFaces.digits(date)
      let seconds = date.formatted(Date.FormatStyle().second(.twoDigits))
      DotMatrix(
        columns: ClockFaces.dots(
          for: digits.hours + ":" + digits.minutes + (style.seconds ? ":" + seconds : ""))
      )
      .frame(height: (size.columns > 1 ? 30 : 20) * style.textSize.scale)
      .padding(.horizontal, 6)
    }
  }

  /// The time with its colons dimmed while the blinking colon is off.
  static func colonText(_ text: String, lit: Bool) -> Text {
    let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
    var result = Text(verbatim: parts.first ?? "")
    for part in parts.dropFirst() {
      result =
        result + Text(verbatim: ":").foregroundStyle(lit ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary))
        + Text(verbatim: part)
    }
    return result
  }

  /// The line under the time in the Dock, as DockFix's date styles; nil for none.
  static func dockDate(
    _ date: Date, style: DockClockStyle.DateStyle, locale: Locale = .autoupdatingCurrent
  ) -> String? {
    switch style {
    case .weekdayDay: dockDate(date, locale: locale)
    case .full: date.formatted(Date.FormatStyle(locale: locale).weekday(.wide).day().month(.wide))
    case .none: nil
    }
  }

  /// The day of the month, then the weekday's short name in capitals: "23 WED".
  static func dockDate(_ date: Date, locale: Locale = .autoupdatingCurrent) -> String {
    let day = date.formatted(Date.FormatStyle(locale: locale).day())
    let weekday = date.formatted(Date.FormatStyle(locale: locale).weekday(.abbreviated))
    return "\(day) \(weekday.uppercased(with: locale))"
  }

  private var islandFace: some View {
    WidgetTile(symbol: "clock", title: Text("Clock"), tint: .orange) {
      TimelineView(.everyMinute) { context in
        if size.rows > 1 {
          month(context.date)
        } else {
          VStack(alignment: .leading, spacing: 0) {
            time(context.date, size: size.columns > 1 ? 30 : 22)
            Text(
              context.date,
              format: size.columns > 1 ? .dateTime.weekday(.wide).day().month(.wide) : .dateTime.weekday()
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
          }
        }
      }
    }
  }

  /// In a 1×1 cell "01:05" at 22 pt is wider than the room left by the padding and was
  /// cut to "01:…" (seen in the dock on 22 Dec 2026): it shrinks instead.
  private func time(_ date: Date, size: CGFloat) -> some View {
    Text(date, format: .dateTime.hour().minute())
      .font(.system(size: size, weight: .semibold, design: .rounded))
      .monospacedDigit()
      .lineLimit(1)
      .minimumScaleFactor(0.6)
  }

  /// 2×2: the time over the current month, today marked.
  private func month(_ date: Date) -> some View {
    let grid = MonthGrid(date: date, calendar: .autoupdatingCurrent)
    return VStack(alignment: .leading, spacing: TsukumoTokens.Spacing.xs) {
      HStack(alignment: .firstTextBaseline) {
        time(date, size: 20)
        Spacer(minLength: TsukumoTokens.Spacing.xs)
        Text(date, format: .dateTime.month(.abbreviated))
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Grid(horizontalSpacing: 0, verticalSpacing: 1) {
        GridRow {
          ForEach(Array(grid.weekdays.enumerated()), id: \.offset) { _, symbol in
            Text(symbol).foregroundStyle(.secondary).frame(maxWidth: .infinity)
          }
        }
        ForEach(Array(grid.weeks.enumerated()), id: \.offset) { _, week in
          GridRow {
            ForEach(Array(week.enumerated()), id: \.offset) { _, day in
              MonthDay(day: day, isToday: day == grid.today)
            }
          }
        }
      }
      .font(.system(size: 9, weight: .medium, design: .rounded))
      .monospacedDigit()
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).day().month(.wide).year()))
    }
  }
}

private struct MonthDay: View {
  let day: Int?
  let isToday: Bool

  var body: some View {
    Text(day.map(String.init) ?? "")
      .foregroundStyle(isToday ? .black : .primary)
      .frame(width: 17, height: 12)
      .background {
        if isToday { Capsule().fill(.orange) }
      }
      .frame(maxWidth: .infinity)
  }
}

/// Days of a month in weeks, starting on the calendar's first weekday.
struct MonthGrid: Equatable {
  /// Very short weekday symbols in display order.
  let weekdays: [String]
  /// Seven cells per week; `nil` is a day of another month.
  let weeks: [[Int?]]
  let today: Int

  init(date: Date, calendar: Calendar) {
    let symbols = calendar.veryShortStandaloneWeekdaySymbols
    let first = calendar.firstWeekday - 1
    weekdays = Array(symbols[first...] + symbols[..<first])
    let start = calendar.dateInterval(of: .month, for: date)?.start ?? date
    let days = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
    let lead = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
    var cells: [Int?] = Array(repeating: nil, count: lead) + (1...days).map { $0 }
    cells += Array(repeating: nil, count: (7 - cells.count % 7) % 7)
    weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    today = calendar.component(.day, from: date)
  }
}
