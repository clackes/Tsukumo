// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// Island silhouette: two concave fillets toward the screen's top edge
/// and two round corners at the bottom. The fillets sit inside the frame, at the sides of the body.
struct IslandShape: Shape {
  var shoulder: CGFloat
  var bottomRadius: CGFloat

  func path(in rect: CGRect) -> Path {
    let shoulder = max(min(shoulder, rect.width / 4, rect.height / 2), 0)
    let left = rect.minX + shoulder
    let right = rect.maxX - shoulder
    let radius = max(min(bottomRadius, (right - left) / 2, rect.height - shoulder), 0)
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.minY))
    path.addQuadCurve(to: CGPoint(x: left, y: rect.minY + shoulder), control: CGPoint(x: left, y: rect.minY))
    path.addArc(
      tangent1End: CGPoint(x: left, y: rect.maxY), tangent2End: CGPoint(x: left + radius, y: rect.maxY),
      radius: radius
    )
    path.addArc(
      tangent1End: CGPoint(x: right, y: rect.maxY), tangent2End: CGPoint(x: right, y: rect.maxY - radius),
      radius: radius
    )
    path.addLine(to: CGPoint(x: right, y: rect.minY + shoulder))
    path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: right, y: rect.minY))
    path.closeSubpath()
    return path
  }
}
