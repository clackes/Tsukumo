// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// Names and offsets for the world clocks. Pure, so it is tested.
enum WorldClocks {
  /// Swivora's four cities (Cupertino's zone, Tokyo, Sydney, Paris).
  static let defaultZones = ["America/Los_Angeles", "Asia/Tokyo", "Australia/Sydney", "Europe/Paris"]
  static let largest = 8

  /// "Los Angeles" from "America/Los_Angeles", "Ho Chi Minh" from "Asia/Ho_Chi_Minh".
  static func city(_ zone: String) -> String {
    guard let last = zone.split(separator: "/").last else { return zone }
    return last.replacingOccurrences(of: "_", with: " ")
  }

  /// The zone's day relative to the local one (−1, 0, +1) and its offset from the local
  /// time: "+8h", "−9h", "+5:30h", "±0h".
  static func offset(of zone: TimeZone, from local: TimeZone, at date: Date) -> (day: Int, text: String) {
    let seconds = zone.secondsFromGMT(for: date) - local.secondsFromGMT(for: date)
    var zoned = Calendar(identifier: .gregorian)
    zoned.timeZone = zone
    var here = Calendar(identifier: .gregorian)
    here.timeZone = local
    let theirs = zoned.dateComponents([.year, .month, .day], from: date)
    let ours = here.dateComponents([.year, .month, .day], from: date)
    let day: Int
    if theirs == ours {
      day = 0
    } else if let theirDay = zoned.date(from: theirs), let ourDay = zoned.date(from: ours) {
      day = theirDay > ourDay ? 1 : -1
    } else {
      day = 0
    }
    let sign = seconds > 0 ? "+" : (seconds < 0 ? "−" : "±")
    let hours = abs(seconds) / 3600
    let minutes = abs(seconds) % 3600 / 60
    let text = minutes == 0 ? "\(sign)\(hours)h" : "\(sign)\(hours):\(String(format: "%02d", minutes))h"
    return (day, text)
  }

  /// Clocks a widget of this size shows: four in 2×2 and in the strip's 4×1, two in 2×1
  /// and in 1×1 (Swivora's pair of capsules).
  static func count(for size: WidgetSize) -> Int {
    size.rows > 1 || size.columns >= 4 ? 4 : 2
  }

  /// The zone's time in digits without AM/PM, as on Swivora's capsules: "21:21" in a
  /// 24-hour locale, "9:21" in a 12-hour one.
  ///
  /// AM/PM is formatted and then taken out: with `amPM: .omitted` macOS 26 pads the hour
  /// in some 12-hour locales ("09:21" in en_US), macOS 27 does not.
  static func digits(_ date: Date, in zone: TimeZone, locale: Locale = .autoupdatingCurrent) -> String {
    let style = Date.FormatStyle(locale: locale, timeZone: zone)
      .hour(.defaultDigits(amPM: .abbreviated)).minute(.twoDigits)
    var text = date.formatted(style.attributedStyle)
    for run in text.runs.reversed() where run.dateField == .amPM { text.removeSubrange(run.range) }
    // The space beside AM/PM can also be a no-break one (U+00A0, U+202F): both are in this set.
    return String(text.characters).trimmingCharacters(in: .whitespaces)
  }

  /// Day in that city (6:00 to 18:00 there): its dial turns white, as Swivora's strip
  /// shows Cupertino's morning on white and Tokyo's night on black.
  static func isDaytime(_ date: Date, in zone: TimeZone) -> Bool {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    return (6..<18).contains(calendar.component(.hour, from: date))
  }

  /// Zones offered in Settings, grouped by region ("Europe", "America", …).
  static func regions(_ identifiers: [String] = TimeZone.knownTimeZoneIdentifiers) -> [(String, [String])] {
    let grouped = Dictionary(grouping: identifiers.filter { $0.contains("/") && !$0.hasPrefix("Etc/") }) {
      String($0.split(separator: "/")[0])
    }
    return grouped.keys.sorted().map { key in (key, grouped[key, default: []].sorted { city($0) < city($1) }) }
  }
}

/// The cities shown, saved in the module's settings (`worldClocks`).
@MainActor
@Observable
final class WorldClocksModel {
  private(set) var zones: [String]
  @ObservationIgnored var onSave: (([String]) -> Void)?

  init(zones: [String]? = nil) {
    self.zones = (zones ?? WorldClocks.defaultZones).filter { TimeZone(identifier: $0) != nil }
  }

  func add(_ zone: String) {
    guard TimeZone(identifier: zone) != nil, !zones.contains(zone), zones.count < WorldClocks.largest else { return }
    zones.append(zone)
    onSave?(zones)
  }

  func remove(_ zone: String) {
    zones.removeAll { $0 == zone }
    onSave?(zones)
  }

  func move(_ zone: String, by offset: Int) {
    guard let index = zones.firstIndex(of: zone) else { return }
    let target = min(max(index + offset, 0), zones.count - 1)
    guard target != index else { return }
    zones.swapAt(index, target)
    onSave?(zones)
  }
}

/// Analog clocks of other cities, as Swivora's top strip and clock page: a dark dial,
/// the city and its day and offset. 1×1 two cities on capsules, 2×1 two, 2×2 and 4×1
/// four. Redrawn once a minute while on screen.
struct WorldClocksWidget: View {
  let size: WidgetSize
  let model: WorldClocksModel

  private var count: Int { WorldClocks.count(for: size) }

  var body: some View {
    if size.columns == 1, size.rows == 1, !model.zones.isEmpty {
      TimelineView(.everyMinute) { context in
        CapsuleClocks(zones: Array(model.zones.prefix(count)), date: context.date)
      }
    } else {
      dials
    }
  }

  private var dials: some View {
    TimelineView(.everyMinute) { context in
      let zones = Array(model.zones.prefix(count))
      Group {
        if zones.isEmpty {
          Text("Add cities in Settings → Edge Islands.").font(.caption).foregroundStyle(.secondary)
        } else if count == 4, size.rows > 1 {
          Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow { cells(zones.prefix(2), date: context.date, dial: 40) }
            GridRow { cells(zones.dropFirst(2), date: context.date, dial: 40) }
          }
        } else {
          HStack(spacing: 8) { cells(zones[...], date: context.date, dial: 32) }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .modifier(WidgetSurface())
  }

  private func cells(_ zones: ArraySlice<String>, date: Date, dial: CGFloat) -> some View {
    ForEach(zones, id: \.self) { zone in
      WorldClockCell(zone: zone, date: date, dial: dial).frame(maxWidth: .infinity)
    }
  }
}

/// 1×1: Swivora's pair of capsules side by side, the first city on white, the second on
/// orange, each a small dark dial over the time in digits and the city.
private struct CapsuleClocks: View {
  let zones: [String]
  let date: Date

  var body: some View {
    HStack(spacing: 4) {
      ForEach(Array(zones.enumerated()), id: \.element) { index, zone in
        CapsuleClock(zone: zone, date: date, fill: index == 0 ? Color(white: 0.93) : .orange)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

private struct CapsuleClock: View {
  let zone: String
  let date: Date
  let fill: Color

  var body: some View {
    let timeZone = TimeZone(identifier: zone) ?? .current
    VStack(spacing: 1) {
      AnalogDial(date: date, timeZone: timeZone).frame(width: 27, height: 27)
      // Formatted here: `Text(_:format:)` puts the environment's time zone into the style.
      Text(verbatim: WorldClocks.digits(date, in: timeZone))
        .font(.system(size: 12, weight: .bold, design: .rounded))
        .monospacedDigit()
        .padding(.top, 3)
      Text(verbatim: WorldClocks.city(zone))
        .font(.system(size: 6.5, weight: .semibold))
        .opacity(0.6)
    }
    .lineLimit(1)
    .minimumScaleFactor(0.6)
    .foregroundStyle(.black)
    .padding(.horizontal, 3)
    .frame(maxWidth: 36, maxHeight: .infinity)
    .background(fill, in: Capsule(style: .continuous))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: WorldClocks.city(zone)))
    .accessibilityValue(
      Text(verbatim: date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timeZone))))
  }
}

private struct WorldClockCell: View {
  let zone: String
  let date: Date
  let dial: CGFloat

  var body: some View {
    let timeZone = TimeZone(identifier: zone) ?? .current
    let offset = WorldClocks.offset(of: timeZone, from: .autoupdatingCurrent, at: date)
    VStack(spacing: 2) {
      AnalogDial(date: date, timeZone: timeZone, isLight: WorldClocks.isDaytime(date, in: timeZone))
        .frame(width: dial, height: dial)
      Text(verbatim: WorldClocks.city(zone))
        .font(.system(size: 9.5, weight: .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
      HStack(spacing: 2) {
        Text(dayText(offset.day))
        Text(verbatim: offset.text)
      }
      .foregroundStyle(.secondary)
    }
    .font(.system(size: 8.5))
    .foregroundStyle(.primary)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: WorldClocks.city(zone)))
    .accessibilityValue(
      Text(verbatim: date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timeZone))))
  }

  private func dayText(_ day: Int) -> LocalizedStringKey {
    switch day {
    case 1: "Tomorrow"
    case -1: "Yesterday"
    default: "Today"
    }
  }
}

/// A clock face with hour ticks and an orange centre: dark with white hands, or white
/// with dark hands (`isLight`, the city's daytime).
struct AnalogDial: View {
  let date: Date
  let timeZone: TimeZone
  var isLight = false

  private var ink: Color { isLight ? Color(white: 0.1) : .white }

  var body: some View {
    Canvas { context, size in
      let side = min(size.width, size.height)
      let center = CGPoint(x: size.width / 2, y: size.height / 2)
      let radius = side / 2
      context.fill(
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: side, height: side)),
        with: .color(isLight ? Color(white: 0.95) : Color(white: 0.1)))
      context.stroke(
        Path(
          ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: side, height: side).insetBy(
            dx: 0.5, dy: 0.5)), with: .color(ink.opacity(0.15)), lineWidth: 1)
      for hour in 0..<12 {
        let angle = Double(hour) / 12 * 2 * .pi
        let long = hour % 3 == 0
        var tick = Path()
        tick.move(to: point(center, radius * (long ? 0.72 : 0.8), angle))
        tick.addLine(to: point(center, radius * 0.9, angle))
        context.stroke(
          tick, with: .color(ink.opacity(long ? 0.9 : 0.5)), lineWidth: max(1, side * (long ? 0.04 : 0.025)))
      }
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = timeZone
      let parts = calendar.dateComponents([.hour, .minute], from: date)
      let minutes = Double(parts.minute ?? 0)
      let hours = Double((parts.hour ?? 0) % 12) + minutes / 60
      hand(&context, center, radius * 0.5, hours / 12 * 2 * .pi, width: side * 0.07)
      hand(&context, center, radius * 0.78, minutes / 60 * 2 * .pi, width: side * 0.045)
      let dot = side * 0.09
      context.fill(
        Path(ellipseIn: CGRect(x: center.x - dot / 2, y: center.y - dot / 2, width: dot, height: dot)),
        with: .color(.orange))
    }
    .accessibilityHidden(true)
  }

  private func point(_ center: CGPoint, _ length: CGFloat, _ angle: Double) -> CGPoint {
    CGPoint(x: center.x + length * sin(angle), y: center.y - length * cos(angle))
  }

  private func hand(
    _ context: inout GraphicsContext, _ center: CGPoint, _ length: CGFloat, _ angle: Double, width: CGFloat
  ) {
    var path = Path()
    path.move(to: center)
    path.addLine(to: point(center, length, angle))
    context.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: max(1, width), lineCap: .round))
  }
}

/// Settings → Islands → World Clocks: the cities, in order.
struct WorldClocksSection: View {
  let model: WorldClocksModel

  var body: some View {
    Section {
      ForEach(model.zones, id: \.self) { zone in
        HStack {
          Text(verbatim: WorldClocks.city(zone))
          Text(verbatim: zone).foregroundStyle(.secondary).font(.caption)
          Spacer()
          Button {
            model.move(zone, by: -1)
          } label: {
            Image(systemName: "chevron.up")
          }
          .help(Text("Move up"))
          Button {
            model.move(zone, by: 1)
          } label: {
            Image(systemName: "chevron.down")
          }
          .help(Text("Move down"))
          Button(role: .destructive) {
            model.remove(zone)
          } label: {
            Image(systemName: "minus.circle")
          }
          .help(Text("Remove"))
        }
        .buttonStyle(.borderless)
      }
      Menu("Add City") {
        ForEach(WorldClocks.regions(), id: \.0) { region, zones in
          Menu(region) {
            ForEach(zones, id: \.self) { zone in
              Button(WorldClocks.city(zone)) { model.add(zone) }
            }
          }
        }
      }
      .disabled(model.zones.count >= WorldClocks.largest)
    } header: {
      Text("World Clocks")
    } footer: {
      Text("The World Clocks widget shows the first cities: two or four, by its size.")
    }
  }
}
