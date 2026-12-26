// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

/// The ruler above the timer's digits: an hour in ticks of two minutes, a taller one
/// every ten. Pure, so the mapping is tested.
enum TimerRuler {
  static let ticks = 30
  static let longest: TimeInterval = 60 * 60

  /// Whole minutes for a point along the ruler (0…1), at least one.
  static func seconds(at fraction: Double) -> TimeInterval {
    let minutes = (min(max(fraction, 0), 1) * longest / 60).rounded()
    return max(1, minutes) * 60
  }

  /// How many ticks `seconds` lights.
  static func lit(_ seconds: TimeInterval) -> Int {
    let perTick = longest / Double(ticks)
    return Int((min(max(seconds, 0), longest) / perTick).rounded(.up))
  }
}

/// The Timer as Swivora's (DESIGN.md §2.1.2, 22 Dec 2026): no title, a ruler of ticks
/// to drag for the duration, large orange digits and a round red button. While it runs
/// the ruler empties every ten seconds and the digits count by themselves.
struct TimerWidget: View {
  let size: WidgetSize
  let model: CountdownModel
  @Environment(\.widgetAccent) private var accent
  private static let presets: [TimeInterval] = [60, 5 * 60, 10 * 60, 25 * 60]

  private var tint: Color { accent ?? .orange }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      TimerRulerView(model: model, tint: tint)
      HStack(alignment: .center, spacing: 6) {
        digits
        Spacer(minLength: 4)
        controls
      }
      if size.rows > 1 { presets }
    }
    .frame(maxHeight: .infinity, alignment: .center)
    .modifier(WidgetSurface())
  }

  private var digits: some View {
    Group {
      if let end = model.end {
        // The end can pass a moment before the model notices: never a reversed range.
        let now = Date()
        Text(timerInterval: now...max(now, end), countsDown: true)
      } else {
        Text(Duration.seconds(model.remainingWhenPaused ?? model.lastDuration), format: .time(pattern: .minuteSecond))
      }
    }
    .font(.system(size: 30, weight: .semibold, design: .rounded))
    .monospacedDigit()
    .foregroundStyle(tint.opacity(model.isRunning ? 1 : 0.9))
    .lineLimit(1)
    .minimumScaleFactor(0.6)
  }

  @ViewBuilder private var controls: some View {
    if model.isRunning || model.remainingWhenPaused != nil {
      button("xmark", size: 22, fill: .white.opacity(0.14), label: "Reset") { model.reset() }
    }
    if model.isRunning {
      button("pause.fill", size: 30, fill: .red, label: "Pause") { model.pause() }
    } else if model.remainingWhenPaused != nil {
      button("play.fill", size: 30, fill: .red, label: "Resume") { model.resume() }
    } else {
      button("play.fill", size: 30, fill: .red, label: "Start") { model.start(model.lastDuration) }
    }
  }

  private var presets: some View {
    HStack(spacing: 4) {
      ForEach(Self.presets, id: \.self) { seconds in
        Button {
          model.start(seconds)
        } label: {
          Text(Duration.seconds(seconds).formatted(.units(allowed: [.minutes], width: .narrow)))
            .font(.system(size: 10.5, weight: .semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 22)
            .background(.white.opacity(0.1), in: Capsule())
        }
        .buttonStyle(.plain)
      }
    }
  }

  private func button(
    _ symbol: String, size: CGFloat, fill: Color, label: LocalizedStringKey, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: size * 0.38, weight: .bold))
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(fill, in: Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(label))
  }
}

private struct TimerRulerView: View {
  let model: CountdownModel
  let tint: Color

  var body: some View {
    Group {
      if let end = model.end {
        // Running: the lit part shrinks with the time left.
        TimelineView(.periodic(from: .now, by: 10)) { context in
          ticks(lit: TimerRuler.lit(end.timeIntervalSince(context.date)))
        }
      } else {
        ticks(lit: TimerRuler.lit(model.remainingWhenPaused ?? model.lastDuration))
          .overlay { DragArea(model: model) }
      }
    }
    .frame(height: 12)
    .accessibilityElement()
    .accessibilityLabel(Text("Duration"))
    .accessibilityValue(Text(Duration.seconds(model.lastDuration).formatted(.units(allowed: [.minutes]))))
    .accessibilityAdjustableAction { direction in
      let step: TimeInterval = direction == .increment ? 60 : -60
      model.select(min(TimerRuler.longest, model.lastDuration + step))
    }
  }

  private func ticks(lit: Int) -> some View {
    HStack(alignment: .bottom, spacing: 0) {
      ForEach(0..<TimerRuler.ticks, id: \.self) { index in
        Capsule()
          .fill(index < lit ? AnyShapeStyle(tint) : AnyShapeStyle(.white.opacity(0.22)))
          .frame(width: 2, height: index % 5 == 4 ? 12 : 7)
          .frame(maxWidth: .infinity)
      }
    }
    .frame(maxHeight: .infinity, alignment: .bottom)
  }
}

/// Dragging or clicking along the ruler chooses the duration.
private struct DragArea: View {
  let model: CountdownModel

  var body: some View {
    GeometryReader { proxy in
      Color.clear
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              guard proxy.size.width > 0 else { return }
              model.select(TimerRuler.seconds(at: value.location.x / proxy.size.width))
            }
        )
    }
  }
}
