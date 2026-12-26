// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

/// DockFix's other clock faces (RESEARCH-NOTCHNOOK-DOCKFIX.md, Clock): the time in
/// words, on dots and on flip cards. Pure parts first, so they are tested.
enum ClockFaces {
  private static let hours = [
    "twelve", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
  ]

  /// Words for the minutes, by five: what comes before the hour.
  private static let phrases: [Int: [String]] = [
    5: ["five", "past"], 10: ["ten", "past"], 15: ["quarter", "past"], 20: ["twenty", "past"],
    25: ["twenty-five", "past"], 30: ["half", "past"], 35: ["twenty-five", "to"], 40: ["twenty", "to"],
    45: ["quarter", "to"], 50: ["ten", "to"], 55: ["five", "to"],
  ]

  /// The time in words, by five minutes as word clocks count: "ten o'clock", "quarter
  /// past ten", "twenty-five to eleven". One word per line; `hour` is the hour's line.
  static func words(hour: Int, minute: Int) -> (lines: [String], hour: Int) {
    let step = (minute / 5) * 5
    let index = step < 35 ? hour : hour + 1
    let name = hours[((index % 12) + 12) % 12]
    guard let phrase = phrases[step] else { return ([name, "o'clock"], 0) }
    return (phrase + [name], phrase.count)
  }

  /// Five-by-seven dot glyphs for the dot matrix face: each row is five bits, the left
  /// dot first.
  private static let glyphs: [Character: [UInt8]] = [
    "0": [0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E], "1": [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E],
    "2": [0x0E, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1F], "3": [0x1F, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0E],
    "4": [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02], "5": [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E],
    "6": [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E], "7": [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08],
    "8": [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E], "9": [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C],
    ":": [0x00, 0x04, 0x04, 0x00, 0x04, 0x04, 0x00],
  ]

  /// A character's seven rows of dots; blank for characters it does not know.
  static func glyph(_ character: Character) -> [UInt8] {
    glyphs[character] ?? [UInt8](repeating: 0, count: 7)
  }

  /// Dots lit for a text, column by column: five per glyph (one for the colon) with
  /// one dark column between characters. `columns[x][y]`, seven rows each.
  static func dots(for text: String) -> [[Bool]] {
    var columns: [[Bool]] = []
    for (index, character) in text.enumerated() {
      if index > 0 { columns.append([Bool](repeating: false, count: 7)) }
      let rows = glyph(character)
      let span = character == ":" ? 2...2 : 0...4
      for bit in span {
        columns.append(rows.map { $0 & (0x10 >> UInt8(bit)) != 0 })
      }
    }
    return columns
  }

  /// Hours and minutes as the locale counts hours, always two digits each: "09:05".
  static func digits(_ date: Date, locale: Locale = .autoupdatingCurrent) -> (hours: String, minutes: String) {
    let hours = date.formatted(Date.FormatStyle(locale: locale).hour(.twoDigits(amPM: .omitted)))
    let minutes = date.formatted(Date.FormatStyle(locale: locale).minute(.twoDigits))
    return (hours, minutes)
  }
}

/// The time in words, as DockFix's Word face, the hour in orange: "ten / past / two" in
/// 1×1, "ten past / two" in 2×1. Redrawn once a minute while on screen.
struct WordClockWidget: View {
  let size: WidgetSize

  var body: some View {
    TimelineView(.everyMinute) { context in
      let parts = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: context.date)
      let words = ClockFaces.words(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
      let isWide = size.columns > 1
      VStack(alignment: .leading, spacing: isWide ? 1 : -2) {
        ForEach(Array(lines(words, isWide: isWide).enumerated()), id: \.offset) { _, line in
          Text(verbatim: line.text)
            .font(.system(size: isWide ? 21 : 15, weight: line.isHour ? .heavy : .semibold))
            .foregroundStyle(line.isHour ? Color.orange : .primary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        if isWide {
          Spacer(minLength: 0)
          Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isWide ? .topLeading : .leading)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text("Clock"))
      .accessibilityValue(Text(verbatim: words.lines.joined(separator: " ")))
    }
    .modifier(WidgetSurface())
  }

  /// 1×1 a word per line; 2×1 the words around the hour on one line, the hour on its own.
  private func lines(_ words: (lines: [String], hour: Int), isWide: Bool) -> [(text: String, isHour: Bool)] {
    guard isWide else { return words.lines.enumerated().map { (text: $1, isHour: $0 == words.hour) } }
    let before = words.lines[..<words.hour].joined(separator: " ")
    let after = words.lines[(words.hour + 1)...].joined(separator: " ")
    let all: [(text: String, isHour: Bool)] = [
      (text: before, isHour: false), (text: words.lines[words.hour], isHour: true), (text: after, isHour: false),
    ]
    return all.filter { !$0.text.isEmpty }
  }
}

/// The time on a grid of dots, as DockFix's Dot Matrix face: lit dots orange, the
/// others faint, the date below. No seconds: it is redrawn once a minute, also when
/// it sits in the Dock all day.
struct DotMatrixClockWidget: View {
  var body: some View {
    TimelineView(.everyMinute) { context in
      let digits = ClockFaces.digits(context.date)
      VStack(alignment: .leading, spacing: 6) {
        DotMatrix(columns: ClockFaces.dots(for: digits.hours + ":" + digits.minutes))
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        Text(context.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
          .font(.caption2)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text("Clock"))
      .accessibilityValue(Text(context.date, format: .dateTime.hour().minute()))
    }
    .modifier(WidgetSurface())
  }
}

struct DotMatrix: View {
  let columns: [[Bool]]

  var body: some View {
    Canvas { context, size in
      guard !columns.isEmpty else { return }
      let pitch = min(size.width / CGFloat(columns.count), size.height / 7)
      let dot = pitch * 0.7
      let origin = CGPoint(
        x: (size.width - pitch * CGFloat(columns.count)) / 2, y: (size.height - pitch * 7) / 2)
      for (across, column) in columns.enumerated() {
        for (down, isLit) in column.enumerated() {
          let rect = CGRect(
            x: origin.x + CGFloat(across) * pitch + (pitch - dot) / 2,
            y: origin.y + CGFloat(down) * pitch + (pitch - dot) / 2, width: dot, height: dot)
          context.fill(Path(ellipseIn: rect), with: .color(isLit ? .orange : .white.opacity(0.05)))
        }
      }
    }
    .accessibilityHidden(true)
  }
}

/// Hours and minutes on two cards split by a hinge, as DockFix's Flip face. The digits
/// roll when they change (at the minute redraw); nothing moves in between.
struct FlipClockWidget: View {
  var body: some View {
    TimelineView(.everyMinute) { context in
      let digits = ClockFaces.digits(context.date)
      VStack(spacing: 5) {
        HStack(spacing: 6) {
          FlipCard(text: digits.hours)
          FlipCard(text: digits.minutes)
        }
        Text(context.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
          .font(.caption2)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text("Clock"))
      .accessibilityValue(Text(context.date, format: .dateTime.hour().minute()))
    }
    .modifier(WidgetSurface())
  }
}

private struct FlipCard: View {
  let text: String

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 7, style: .continuous)
        .fill(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.13)], startPoint: .top, endPoint: .bottom))
      Text(verbatim: text)
        .font(.system(size: 30, weight: .bold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(Color(white: 0.95))
        .contentTransition(.numericText())
        .lineLimit(1)
        .minimumScaleFactor(0.6)
      // The hinge across the middle of the card.
      Rectangle().fill(.black.opacity(0.55)).frame(height: 1.5)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .animation(.spring(duration: 0.5, bounce: 0.2), value: text)
  }
}
