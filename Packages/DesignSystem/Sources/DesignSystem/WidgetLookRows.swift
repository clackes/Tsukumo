// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// The rows for the widgets' look, the same in Settings → Dock and Settings → Edge
/// Islands: a change in one shows in the other.
public struct WidgetLookRows: View {
  @Binding private var look: WidgetLook

  public init(look: Binding<WidgetLook>) {
    _look = look
  }

  public var body: some View {
    LabeledContent("Background") {
      HStack(spacing: TsukumoTokens.Spacing.sm) {
        Slider(value: $look.background, in: WidgetLook.backgroundRange, step: 0.01).frame(minWidth: 160)
        Text(verbatim: "\(Int((look.background * 100).rounded()))%")
          .monospacedDigit()
          .frame(minWidth: 64, alignment: .trailing)
      }
    }
    Picker("Accent color", selection: $look.accent) {
      ForEach(WidgetAccent.allCases, id: \.self) { Text($0.title).tag($0) }
    }
  }
}

/// The clock's options, wherever the Clock widget is one row tall.
public struct ClockStyleRows: View {
  @Binding private var style: DockClockStyle

  public init(style: Binding<DockClockStyle>) {
    _style = style
  }

  public var body: some View {
    Picker("Clock face", selection: $style.face) {
      Text("Digital").tag(DockClockStyle.Face.digital)
      Text("Dot Matrix").tag(DockClockStyle.Face.dotMatrix)
    }
    Picker("Clock text size", selection: $style.textSize) {
      Text("Small").tag(DockClockStyle.TextSize.small)
      Text("Medium").tag(DockClockStyle.TextSize.medium)
      Text("Large").tag(DockClockStyle.TextSize.large)
    }
    Picker("Date under the time", selection: $style.dateStyle) {
      Text(verbatim: ClockDateSample.weekdayDay).tag(DockClockStyle.DateStyle.weekdayDay)
      Text(verbatim: ClockDateSample.full).tag(DockClockStyle.DateStyle.full)
      Text("None").tag(DockClockStyle.DateStyle.none)
    }
    Toggle("Show seconds", isOn: $style.seconds)
    Toggle("Blink the colon", isOn: $style.blinkColon)
      .disabled(style.face != .digital)
    Toggle("Leading zero on the hour", isOn: $style.leadingZero)
      .disabled(style.face != .digital)
  }
}

/// Today's date as each of the clock's date styles writes it, for the picker.
enum ClockDateSample {
  static var weekdayDay: String {
    let now = Date()
    let day = now.formatted(.dateTime.day())
    return "\(day) \(now.formatted(.dateTime.weekday(.abbreviated)).uppercased())"
  }

  static var full: String { Date().formatted(.dateTime.weekday(.wide).day().month(.wide)) }
}
