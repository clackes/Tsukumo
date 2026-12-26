// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreServices
import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// One day of the activity grid.
struct ActivityDay: Hashable, Sendable {
  let date: Date
  let count: Int
}

/// The grid of Swivora's Overview page, from local data (DESIGN.md §2.1.8): how many
/// apps and files were opened each day, as Spotlight remembers them. Pure, so tested.
enum ActivityGrid {
  static let weeks = 20

  /// Opens per day (keyed by the start of the day).
  static func counts(_ dates: [Date], calendar: Calendar) -> [Date: Int] {
    var counts: [Date: Int] = [:]
    for date in dates { counts[calendar.startOfDay(for: date), default: 0] += 1 }
    return counts
  }

  /// Columns of seven days, oldest first; the last column holds today. Rows start on
  /// the calendar's first weekday; days after today are nil.
  static func columns(counts: [Date: Int], today: Date, weeks: Int, calendar: Calendar) -> [[ActivityDay?]] {
    let day = calendar.startOfDay(for: today)
    guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: day)?.start,
      let first = calendar.date(byAdding: .day, value: -7 * (weeks - 1), to: thisWeek)
    else { return [] }
    return (0..<weeks).map { column in
      (0..<7).map { row -> ActivityDay? in
        guard let date = calendar.date(byAdding: .day, value: column * 7 + row, to: first), date <= day else {
          return nil
        }
        return ActivityDay(date: date, count: counts[date] ?? 0)
      }
    }
  }

  /// The busy days' quartiles: counts up to each one get levels 1, 2 and 3; above, 4.
  static func thresholds(_ counts: [Int]) -> [Int] {
    let busy = counts.filter { $0 > 0 }.sorted()
    guard !busy.isEmpty else { return [1, 1, 1] }
    return [0.25, 0.5, 0.75].map { busy[min(busy.count - 1, Int(Double(busy.count) * $0))] }
  }

  /// 0 for a day without opens, otherwise 1…4.
  static func level(_ count: Int, thresholds: [Int]) -> Int {
    guard count > 0 else { return 0 }
    return 1 + thresholds.filter { count > $0 }.count
  }

  /// The column where each month starts, for the labels under the grid.
  static func monthStarts(_ columns: [[ActivityDay?]], calendar: Calendar) -> [(column: Int, month: Date)] {
    var starts: [(column: Int, month: Date)] = []
    var previous: Int?
    for (index, column) in columns.enumerated() {
      guard let date = column.compactMap(\.self).last?.date else { continue }
      let month = calendar.component(.month, from: date)
      if month != previous { starts.append((index, date)) }
      previous = month
    }
    // The first, partial month keeps its label only if the next one leaves it room.
    if starts.count > 1, starts[1].column - starts[0].column < 3 { starts.removeFirst() }
    return starts
  }
}

/// Dates on which apps and files were used, from Spotlight (`kMDItemUsedDates`): no
/// permission, no network. Only what the launcher lists counts, apps and files in the
/// home folder: inside Tsukumo the same query also returned tens of thousands of dates
/// from Library (seen live, 22 Dec 2026). A second or two, so off the main thread.
enum ActivitySpotlight {
  static func useDates(days: Int) -> [Date] {
    let text = "kMDItemLastUsedDate >= $time.today(-\(days))"
    guard let query = MDQueryCreate(kCFAllocatorDefault, text as CFString, nil, nil),
      MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue))
    else { return [] }
    let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
    let home = NSHomeDirectory()
    var dates: [Date] = []
    for index in 0..<MDQueryGetResultCount(query) {
      guard let raw = MDQueryGetResultAtIndex(query, index) else { continue }
      let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
      guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String,
        path.hasSuffix(".app") ? LauncherIndex.isListedApp(path) : LauncherIndex.isListedDocument(path, home: home)
      else { continue }
      let used = MDItemCopyAttribute(item, "kMDItemUsedDates" as CFString) as? [Date] ?? []
      dates += used.filter { $0 >= cutoff }
    }
    return dates
  }
}

/// The counts, read when a grid appears and at most every half hour after that.
@MainActor
@Observable
final class ActivityModel {
  private(set) var counts: [Date: Int] = [:]
  private(set) var isLoaded = false
  @ObservationIgnored private var loadedAt: Date?
  @ObservationIgnored private var viewers = 0
  @ObservationIgnored private var loading: Task<Void, Never>?
  static let maxAge: TimeInterval = 30 * 60

  func viewerAppeared() {
    viewers += 1
    guard viewers == 1 else { return }
    let now = Date()
    if let loadedAt, now.timeIntervalSince(loadedAt) < Self.maxAge,
      Calendar.current.isDate(loadedAt, inSameDayAs: now)
    {
      return
    }
    loading?.cancel()
    loading = Task { [weak self] in
      let days = ActivityGrid.weeks * 7 + 7
      let counts = await Task.detached(priority: .utility) {
        ActivityGrid.counts(ActivitySpotlight.useDates(days: days), calendar: .current)
      }.value
      guard !Task.isCancelled, let self else { return }
      self.counts = counts
      self.loadedAt = Date()
      self.isLoaded = true
    }
  }

  func viewerDisappeared() {
    viewers = max(0, viewers - 1)
    guard viewers == 0 else { return }
    loading?.cancel()
    loading = nil
  }
}

/// Swivora's contribution grid with what this Mac knows: apps and files opened per
/// day over twenty weeks. 2×1 is the grid alone; 2×2 adds today's count and the months.
struct ActivityWidget: View {
  let size: WidgetSize
  let model: ActivityModel
  @Environment(\.widgetAccent) private var accent

  var body: some View {
    let calendar = Calendar.current
    let columns = ActivityGrid.columns(
      counts: model.counts, today: Date(), weeks: ActivityGrid.weeks, calendar: calendar)
    let thresholds = ActivityGrid.thresholds(Array(model.counts.values))
    VStack(alignment: .leading, spacing: 5) {
      if size.rows > 1 { header(columns) }
      ActivityCells(columns: columns, thresholds: thresholds, tint: accent ?? .white)
        .opacity(model.isLoaded ? 1 : 0.4)
      if size.rows > 1 { months(columns, calendar: calendar) }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    .modifier(WidgetSurface())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text("Activity"))
    .accessibilityValue(Text("\(today(columns)) opened today, \(total(columns)) in \(ActivityGrid.weeks) weeks"))
    .onAppear { model.viewerAppeared() }
    .onDisappear { model.viewerDisappeared() }
  }

  private func header(_ columns: [[ActivityDay?]]) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text("Activity").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        Text(verbatim: "\(today(columns))")
          .font(.system(size: 22, weight: .semibold, design: .rounded))
          .monospacedDigit()
        Text("opened today").font(.caption2).foregroundStyle(.secondary)
      }
      Text("\(total(columns)) apps and files in \(ActivityGrid.weeks) weeks")
        .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
    }
  }

  private func months(_ columns: [[ActivityDay?]], calendar: Calendar) -> some View {
    GeometryReader { proxy in
      let step = proxy.size.width / CGFloat(max(1, columns.count))
      ForEach(ActivityGrid.monthStarts(columns, calendar: calendar), id: \.column) { start in
        Text(start.month, format: .dateTime.month(.abbreviated))
          .font(.system(size: 8.5, weight: .medium))
          .foregroundStyle(.secondary)
          .fixedSize()
          .offset(x: CGFloat(start.column) * step)
      }
    }
    .frame(height: 10)
  }

  private func today(_ columns: [[ActivityDay?]]) -> Int {
    columns.last?.compactMap(\.self).last?.count ?? 0
  }

  private func total(_ columns: [[ActivityDay?]]) -> Int {
    columns.joined().compactMap(\.self).reduce(0) { $0 + $1.count }
  }
}

/// The cells, drawn in one Canvas: 140 small squares, brighter for busier days.
private struct ActivityCells: View {
  let columns: [[ActivityDay?]]
  let thresholds: [Int]
  let tint: Color
  private static let opacities: [Double] = [0.09, 0.28, 0.48, 0.72, 0.96]

  var body: some View {
    Canvas { context, size in
      guard !columns.isEmpty else { return }
      let pitch = min(size.width / CGFloat(columns.count), size.height / 7)
      let cell = pitch * 0.78
      let originX = (size.width - pitch * CGFloat(columns.count)) / 2
      let originY = (size.height - pitch * 7) / 2
      for (column, days) in columns.enumerated() {
        for (row, day) in days.enumerated() {
          guard let day else { continue }
          let rect = CGRect(
            x: originX + CGFloat(column) * pitch, y: originY + CGFloat(row) * pitch, width: cell, height: cell)
          let level = ActivityGrid.level(day.count, thresholds: thresholds)
          context.fill(
            Path(roundedRect: rect, cornerRadius: cell * 0.28),
            with: .color(tint.opacity(Self.opacities[level])))
        }
      }
    }
  }
}
