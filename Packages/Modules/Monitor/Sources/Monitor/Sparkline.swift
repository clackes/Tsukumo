// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// Line chart without axes: the latest sample sits on the right and the curve grows
/// from the right until the buffer is full. `scale` is the full-scale value.
struct Sparkline: View {
  struct Series {
    let values: [Double]
    let color: Color
    let filled: Bool
  }

  let series: [Series]
  let capacity: Int
  let scale: Double
  /// On open the line is drawn from left to right.
  @State private var drawn = false

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 4, style: .continuous)
        .fill(.primary.opacity(0.04))
      ForEach(series.indices, id: \.self) { index in
        let item = series[index]
        if item.filled {
          SparklineShape(values: item.values, capacity: capacity, scale: scale, closed: true)
            .fill(
              LinearGradient(
                colors: [item.color.opacity(0.45), item.color.opacity(0.05)], startPoint: .top, endPoint: .bottom)
            )
            .opacity(drawn ? 1 : 0)
        }
        SparklineShape(values: item.values, capacity: capacity, scale: scale, closed: false)
          .trim(from: 0, to: drawn ? 1 : 0)
          .stroke(item.color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
      }
    }
    .animation(.easeOut(duration: 0.7), value: drawn)
    .onAppear { drawn = true }
  }
}

struct SparklineShape: Shape {
  let values: [Double]
  let capacity: Int
  let scale: Double
  let closed: Bool

  func path(in rect: CGRect) -> Path {
    var path = Path()
    guard !values.isEmpty, capacity > 1, scale > 0 else { return path }
    let step = rect.width / CGFloat(capacity - 1)
    let inset: CGFloat = 1.5
    let height = rect.height - inset * 2
    // The most recent sample sits on the right edge.
    let offset = capacity - values.count
    let points = values.enumerated().map { index, value in
      CGPoint(
        x: rect.minX + CGFloat(index + offset) * step,
        y: rect.maxY - inset - CGFloat(min(max(value / scale, 0), 1)) * height)
    }
    path.move(to: closed ? CGPoint(x: points[0].x, y: rect.maxY) : points[0])
    if closed { path.addLine(to: points[0]) }
    for point in points.dropFirst() { path.addLine(to: point) }
    if closed {
      path.addLine(to: CGPoint(x: points[points.count - 1].x, y: rect.maxY))
      path.closeSubpath()
    }
    return path
  }
}
