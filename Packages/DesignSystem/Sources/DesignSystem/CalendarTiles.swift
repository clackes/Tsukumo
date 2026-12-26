// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// Pieces of Swivora's date tile shared by Up Next (Island) and Today (Islands), so the
/// two look the same (DESIGN.md §2.1.8, §2.1.9).
public enum CalendarTint {
  public static let accent = Color(red: 0.93, green: 0.33, blue: 0.4)
  public static let gradient = LinearGradient(
    colors: [accent, Color(red: 0.72, green: 0.2, blue: 0.32)], startPoint: .topLeading,
    endPoint: .bottomTrailing)

  /// "Now", "14:30", or "Tomorrow 9:00" / "Thu 9:00" for later days. An all-day event
  /// has no time: "All day" today, then "Tomorrow" or "Thu".
  public static func when(
    _ start: Date, now: Date, isAllDay: Bool = false, calendar: Calendar = .autoupdatingCurrent
  ) -> String {
    let isTomorrow = calendar.date(byAdding: .day, value: 1, to: now).map { calendar.isDate(start, inSameDayAs: $0) }
    var weekday = Date.FormatStyle.dateTime.weekday(.abbreviated)
    weekday.calendar = calendar
    weekday.timeZone = calendar.timeZone
    if isAllDay {
      if start <= now || calendar.isDate(start, inSameDayAs: now) { return String(localized: "All day") }
      return isTomorrow == true ? String(localized: "Tomorrow") : start.formatted(weekday)
    }
    if start <= now { return String(localized: "Now") }
    var style = Date.FormatStyle(date: .omitted, time: .shortened)
    style.calendar = calendar
    style.timeZone = calendar.timeZone
    let time = start.formatted(style)
    if calendar.isDate(start, inSameDayAs: now) { return time }
    if isTomorrow == true { return String(localized: "Tomorrow \(time)") }
    return start.formatted(weekday) + " " + time
  }
}

/// The red tile: today's date, the weekday and, when the calendar can be read, how many
/// events the day has.
public struct CalendarDateTile: View {
  private let now: Date
  private let eventsToday: Int?
  private let isSquare: Bool

  /// `eventsToday` nil hides the count (no calendar access); `isSquare` is the 2×2 shape,
  /// a square at the top instead of a tall column.
  public init(now: Date, eventsToday: Int?, isSquare: Bool = false) {
    self.now = now
    self.eventsToday = eventsToday
    self.isSquare = isSquare
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(now, format: .dateTime.day().month(.abbreviated))
        .font(.system(size: 13, weight: .bold))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Text(now, format: .dateTime.weekday(.wide))
        .font(.system(size: 9.5, weight: .medium))
        .foregroundStyle(.white.opacity(0.8))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Spacer(minLength: 0)
      if let eventsToday {
        Text("^[\(eventsToday) event](inflect: true)")
          .font(.system(size: 9.5, weight: .semibold))
          .foregroundStyle(.white.opacity(0.85))
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
    }
    .padding(7)
    .frame(width: 62, alignment: .topLeading)
    .frame(height: isSquare ? 70 : nil)
    .frame(maxHeight: isSquare ? nil : .infinity, alignment: .topLeading)
    .background(CalendarTint.gradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    .accessibilityElement(children: .combine)
  }
}

/// One coming event: a red bar, the title, when it starts, and "Join" when asked.
public struct UpcomingEventRow: View {
  private let title: String
  private let start: Date
  private let now: Date
  private let isAllDay: Bool
  private let titleLines: Int
  private let join: (() -> Void)?

  public init(
    title: String, start: Date, now: Date, isAllDay: Bool = false, titleLines: Int, join: (() -> Void)? = nil
  ) {
    self.title = title
    self.start = start
    self.now = now
    self.isAllDay = isAllDay
    self.titleLines = titleLines
    self.join = join
  }

  public var body: some View {
    HStack(alignment: .top, spacing: 5) {
      Capsule().fill(CalendarTint.accent).frame(width: 2.5)
      VStack(alignment: .leading, spacing: 0) {
        Text(verbatim: title.isEmpty ? "—" : title)
          .font(.system(size: 10, weight: .semibold))
          .lineLimit(titleLines)
        Text(verbatim: CalendarTint.when(start, now: now, isAllDay: isAllDay))
          .font(.system(size: 9))
          .foregroundStyle(.secondary)
          .lineLimit(1)
        if let join {
          Button("Join", action: join)
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .controlSize(.mini)
            .padding(.top, 2)
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .combine)
  }
}

/// Rows top to bottom, as many as fit whole; the rest are placed outside and clipped by
/// the caller (`.clipped()`), so a long list never spills out of its tile. Up Next 2×2
/// with five holidays of two lines each ran over the tile above it (23 Dec 2026).
public struct FittingVStack: Layout {
  public var spacing: CGFloat

  public init(spacing: CGFloat = 4) {
    self.spacing = spacing
  }

  /// How many rows of these heights fit whole in `available`.
  static func fittingCount(_ heights: [CGFloat], spacing: CGFloat, available: CGFloat) -> Int {
    var used: CGFloat = 0
    for (index, height) in heights.enumerated() {
      used += height + (index > 0 ? spacing : 0)
      // Half a point of slack for rounding.
      if used > available + 0.5 { return index }
    }
    return heights.count
  }

  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
    let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    let natural = heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0))
    return CGSize(width: width, height: min(natural, proposal.height ?? natural))
  }

  public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height }
    let shown = Self.fittingCount(heights, spacing: spacing, available: bounds.height)
    var top = bounds.minY
    for (index, subview) in subviews.enumerated() {
      let origin = CGPoint(x: bounds.minX, y: index < shown ? top : bounds.maxY + 1000)
      subview.place(at: origin, proposal: ProposedViewSize(width: bounds.width, height: heights[index]))
      top += heights[index] + spacing
    }
  }
}
