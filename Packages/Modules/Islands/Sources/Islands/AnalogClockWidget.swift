// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

/// Where the minute ticks of the square face sit. Pure, so it is tested.
enum SquareFace {
  /// Distance from the centre to the edge of a rounded square (half side `half`, corner
  /// radius `corner`) along the direction `angle` (radians, 0 at twelve, clockwise).
  static func distance(at angle: Double, half: CGFloat, corner: CGFloat) -> CGFloat {
    let dx = sin(angle)
    let dy = -cos(angle)
    let straight = half / max(abs(dx), abs(dy))
    let px = straight * dx
    let py = straight * dy
    let inner = half - corner
    guard corner > 0, abs(px) > inner, abs(py) > inner else { return straight }
    // On a corner: the ray meets the corner's circle, centred `inner` from the middle.
    let cx = (px < 0 ? -1 : 1) * inner
    let cy = (py < 0 ? -1 : 1) * inner
    let along = dx * cx + dy * cy
    return along + (along * along - (cx * cx + cy * cy) + corner * corner).squareRoot()
  }

  /// Sixty ticks, a longer one every five minutes.
  static func isLong(_ minute: Int) -> Bool { minute % 5 == 0 }
}

/// Swivora's square clock: minute ticks along the tile's rounded edge, white hands, an
/// orange centre. 1×1 the face alone, 2×2 also the weekday and the day. Redrawn once a
/// minute while on screen, no second hand.
struct AnalogClockWidget: View {
  let size: WidgetSize
  @Environment(\.widgetBackgroundOpacity) private var backgroundOpacity
  @Environment(\.widgetCornerRadius) private var radius

  var body: some View {
    TimelineView(.everyMinute) { context in
      ZStack {
        SquareClockFace(date: context.date, radius: radius)
        if size.rows > 1 {
          Text(context.date, format: .dateTime.weekday(.abbreviated).day())
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.orange)
            .offset(y: WidgetMetrics.frame(size).height * 0.2)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text("Clock"))
      .accessibilityValue(Text(context.date, format: .dateTime.hour().minute()))
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(
      .white.opacity(backgroundOpacity), in: RoundedRectangle(cornerRadius: radius, style: .continuous)
    )
    .overlay(
      RoundedRectangle(cornerRadius: radius, style: .continuous)
        .strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
    )
    .environment(\.colorScheme, .dark)
  }
}

private struct SquareClockFace: View {
  let date: Date
  var radius = WidgetMetrics.radius

  var body: some View {
    Canvas { context, size in
      let side = min(size.width, size.height)
      let center = CGPoint(x: size.width / 2, y: size.height / 2)
      // The tile's corners keep their radius at every size; strokes grow a little.
      let scale = min(side / WidgetMetrics.cell, 1.6)
      let half = side / 2 - 5
      let corner = max(radius - 5, 0)
      for minute in 0..<60 {
        let angle = Double(minute) / 60 * 2 * .pi
        let long = SquareFace.isLong(minute)
        let outer = SquareFace.distance(at: angle, half: half, corner: corner)
        let length = (long ? 6 : 3.5) * scale
        var tick = Path()
        tick.move(to: point(center, outer - length, angle))
        tick.addLine(to: point(center, outer, angle))
        context.stroke(
          tick, with: .color(.white.opacity(long ? 0.9 : 0.35)),
          style: StrokeStyle(lineWidth: (long ? 1.6 : 1) * scale, lineCap: .round))
      }
      let parts = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: date)
      let minutes = Double(parts.minute ?? 0)
      let hours = Double((parts.hour ?? 0) % 12) + minutes / 60
      hand(&context, center, half * 0.52, hours / 12 * 2 * .pi, width: 3.2 * scale)
      hand(&context, center, half * 0.8, minutes / 60 * 2 * .pi, width: 2.2 * scale)
      let dot = 5 * scale
      context.fill(
        Path(ellipseIn: CGRect(x: center.x - dot / 2, y: center.y - dot / 2, width: dot, height: dot)),
        with: .color(.orange))
      let hole = 1.8 * scale
      context.fill(
        Path(ellipseIn: CGRect(x: center.x - hole / 2, y: center.y - hole / 2, width: hole, height: hole)),
        with: .color(.black))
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
    context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: max(1, width), lineCap: .round))
  }
}
