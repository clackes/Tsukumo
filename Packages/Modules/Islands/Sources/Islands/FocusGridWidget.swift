// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// Focus sessions finished each day, for the Focus Grid: Swivora's contribution grid,
/// filled by the Pomodoro instead of an online account. Days are the local calendar's,
/// written "yyyy-MM-dd", so the keys sort as the days do. A year and a week are kept.
struct FocusLog: Codable, Equatable, Sendable {
  static let keptDays = 371
  var days: [String: Int] = [:]

  static func key(for date: Date, calendar: Calendar) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
  }

  func count(on date: Date, calendar: Calendar) -> Int {
    days[Self.key(for: date, calendar: calendar)] ?? 0
  }

  /// One more session on the day of `date`; days older than the kept ones go.
  mutating func record(at date: Date, calendar: Calendar) {
    days[Self.key(for: date, calendar: calendar), default: 0] += 1
    guard let oldest = calendar.date(byAdding: .day, value: -Self.keptDays, to: date) else { return }
    let cutoff = Self.key(for: oldest, calendar: calendar)
    days = days.filter { $0.key >= cutoff }
  }

  /// Columns of weeks, the oldest first and the current one last, each from the
  /// calendar's first weekday; days after today are nil.
  func grid(weeks: Int, endingAt today: Date, calendar: Calendar) -> [[Int?]] {
    guard weeks > 0, let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start else { return [] }
    let end = calendar.startOfDay(for: today)
    return (0..<weeks).map { column in
      let start = calendar.date(byAdding: .day, value: (column - weeks + 1) * 7, to: thisWeek) ?? thisWeek
      return (0..<7).map { row in
        guard let day = calendar.date(byAdding: .day, value: row, to: start), day <= end else { return nil }
        return count(on: day, calendar: calendar)
      }
    }
  }

  /// Days in a row with a session, up to today, or up to yesterday while today has none yet.
  func streak(endingAt today: Date, calendar: Calendar) -> Int {
    var day = calendar.startOfDay(for: today)
    if count(on: day, calendar: calendar) == 0 {
      guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
      day = yesterday
    }
    var streak = 0
    while count(on: day, calendar: calendar) > 0, streak < Self.keptDays {
      streak += 1
      guard let before = calendar.date(byAdding: .day, value: -1, to: day) else { break }
      day = before
    }
    return streak
  }

  /// GitHub's five shades: none, then quarters of the busiest day shown.
  static func level(_ count: Int, busiest: Int) -> Int {
    guard count > 0 else { return 0 }
    guard busiest > 1 else { return 4 }
    return min(4, max(1, Int((Double(count) / Double(busiest) * 4).rounded(.up))))
  }

  /// As many weeks as fit: square cells as tall as seven fit in `height`.
  static func weeks(width: CGFloat, height: CGFloat, gap: CGFloat) -> Int {
    let cell = (height - gap * 6) / 7
    guard cell > 0 else { return 0 }
    return max(1, Int((width + gap) / (cell + gap)))
  }
}

/// The log shared by every Focus Grid; the Pomodoro adds to it at the end of each focus.
@MainActor
@Observable
final class FocusLogModel {
  private(set) var log: FocusLog
  @ObservationIgnored var onChange: (@MainActor (FocusLog) -> Void)?

  init(log: FocusLog = FocusLog()) {
    self.log = log
  }

  func recordSession(at date: Date = Date()) {
    log.record(at: date, calendar: .current)
    onChange?(log)
  }
}

/// The Focus Grid widget (2×1, 2×2, 4×2): a square per day, one column per week, shaded
/// by the focus sessions finished that day; from 2×2 the streak and this week's count
/// above it. Green unless the widgets share an accent.
struct FocusGridWidget: View {
  let size: WidgetSize
  let model: FocusLogModel
  @Environment(\.widgetAccent) private var accent

  private var midnights: PeriodicTimelineSchedule {
    .periodic(from: Calendar.current.startOfDay(for: .now).addingTimeInterval(86_400), by: 86_400)
  }

  var body: some View {
    // Redrawn at midnight, when a new day joins the grid.
    TimelineView(midnights) { context in
      FocusGridContent(size: size, log: model.log, today: context.date, tint: accent ?? .green)
    }
    .modifier(WidgetSurface())
  }
}

/// The grid for given values, so it can be drawn and tested without a model.
struct FocusGridContent: View {
  let size: WidgetSize
  let log: FocusLog
  let today: Date
  let tint: Color
  private let gap: CGFloat = 2
  private var calendar: Calendar { .current }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if size.rows > 1 { header }
      GeometryReader { proxy in
        let weeks = FocusLog.weeks(width: proxy.size.width, height: proxy.size.height, gap: gap)
        let grid = log.grid(weeks: weeks, endingAt: today, calendar: calendar)
        let busiest = grid.joined().compactMap { $0 }.max() ?? 0
        let cell = max(1, (proxy.size.height - gap * 6) / 7)
        HStack(alignment: .top, spacing: gap) {
          ForEach(Array(grid.enumerated()), id: \.offset) { _, week in
            VStack(spacing: gap) {
              ForEach(Array(week.enumerated()), id: \.offset) { _, count in
                square(count, busiest: busiest).frame(width: cell, height: cell)
              }
            }
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text("Focus: a \(log.streak(endingAt: today, calendar: calendar))-day streak"))
  }

  private var header: some View {
    let streak = log.streak(endingAt: today, calendar: calendar)
    let week = log.grid(weeks: 1, endingAt: today, calendar: calendar).first?.compactMap { $0 }.reduce(0, +) ?? 0
    return HStack(spacing: 5) {
      Image(systemName: "square.grid.3x3.fill").font(.system(size: 10, weight: .semibold))
      Text("FOCUS").font(.system(size: 10, weight: .bold))
      Spacer(minLength: 4)
      (size.columns > 2 ? Text("\(week) this week · \(streak)-day streak") : Text("\(streak)-day streak"))
        .font(.system(size: 10, weight: .medium).monospacedDigit())
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
    .foregroundStyle(tint)
  }

  @ViewBuilder private func square(_ count: Int?, busiest: Int) -> some View {
    let shape = RoundedRectangle(cornerRadius: 2, style: .continuous)
    if let count {
      let level = FocusLog.level(count, busiest: busiest)
      shape.fill(
        level == 0 ? AnyShapeStyle(.white.opacity(0.08)) : AnyShapeStyle(tint.opacity(0.25 + 0.1875 * Double(level))))
    } else {
      Color.clear
    }
  }
}
