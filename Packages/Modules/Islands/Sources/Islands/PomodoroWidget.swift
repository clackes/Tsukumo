// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

/// The Pomodoro widget (NotchNook's Pomodoro, 2×1 and 2×2): the phase and its round,
/// the time left counting by itself, start or pause, skip; at 2×2 also the presets and
/// a reset. Red for focus, green for breaks, unless the widgets share an accent.
struct PomodoroWidget: View {
  let size: WidgetSize
  let model: PomodoroModel
  @Environment(\.widgetAccent) private var accent

  private var tint: Color { accent ?? (model.step.phase.isBreak ? .green : .red) }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      header
      HStack(alignment: .center, spacing: 6) {
        digits
        Spacer(minLength: 4)
        controls
      }
      if size.rows > 1 { plans }
    }
    .frame(maxHeight: .infinity, alignment: .center)
    .modifier(WidgetSurface())
  }

  private var header: some View {
    HStack(spacing: 5) {
      Image(systemName: model.step.phase.symbol)
        .font(.system(size: 10, weight: .semibold))
      Text(verbatim: model.step.phase.title.uppercased())
        .font(.system(size: 10, weight: .bold))
        .lineLimit(1)
      Spacer(minLength: 4)
      rounds
    }
    .foregroundStyle(tint)
    .accessibilityElement(children: .combine)
  }

  /// One dot per round, the done ones and the current one filled.
  private var rounds: some View {
    HStack(spacing: 3) {
      ForEach(1...model.plan.rounds, id: \.self) { round in
        Circle()
          .fill(round <= model.step.round ? AnyShapeStyle(tint) : AnyShapeStyle(.white.opacity(0.22)))
          .frame(width: 5, height: 5)
      }
    }
    .accessibilityLabel(Text("Round \(model.step.round) of \(model.plan.rounds)"))
  }

  private var digits: some View {
    Group {
      if let end = model.end {
        // The end can pass a moment before the model notices: never a reversed range.
        let now = Date()
        Text(timerInterval: now...max(now, end), countsDown: true)
      } else {
        let left = model.remainingWhenPaused ?? model.plan.duration(model.step.phase)
        Text(Duration.seconds(left), format: .time(pattern: .minuteSecond))
      }
    }
    .font(.system(size: 28, weight: .semibold, design: .rounded))
    .monospacedDigit()
    .foregroundStyle(.white.opacity(model.isRunning ? 1 : 0.85))
    .lineLimit(1)
    .minimumScaleFactor(0.6)
  }

  @ViewBuilder private var controls: some View {
    button("forward.end.fill", size: 22, fill: .white.opacity(0.14), label: "Skip") { model.skip() }
    if model.isRunning {
      button("pause.fill", size: 30, fill: tint, label: "Pause") { model.pause() }
    } else {
      button("play.fill", size: 30, fill: tint, label: model.isPaused ? "Resume" : "Start") { model.start() }
    }
  }

  private var plans: some View {
    HStack(spacing: 4) {
      ForEach(PomodoroPlan.all) { plan in
        Button {
          model.choose(plan)
        } label: {
          Text(verbatim: plan.label)
            .font(.system(size: 10.5, weight: .semibold))
            .monospacedDigit()
            .frame(maxWidth: .infinity)
            .frame(height: 22)
            .background(.white.opacity(plan == model.plan ? 0.24 : 0.1), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(model.isRunning)
        .accessibilityLabel(Text("\(Int(plan.focus / 60)) minutes of focus, \(Int(plan.shortBreak / 60)) of break"))
      }
      if model.isUnderway {
        button("arrow.counterclockwise", size: 22, fill: .white.opacity(0.14), label: "Reset") { model.reset() }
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
