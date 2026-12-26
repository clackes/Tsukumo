// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// An island that grows out of the screen edge, like the notch out of the top:
/// flat and flush on the edge side, with concave fillets where it meets the
/// bezel and rounded corners on the inner side (DESIGN.md §2.1.2).
struct PeninsulaShape: Shape {
  var side: EdgeSide
  /// Concave fillet radius where the shape joins the edge.
  var fillet: CGFloat = 16
  var corner: CGFloat = 30

  func path(in rect: CGRect) -> Path {
    let fillet = min(fillet, rect.width / 2, rect.height / 4)
    let corner = min(corner, (rect.width - fillet) / 2, (rect.height - 2 * fillet) / 2)
    // Drawn for the right edge, mirrored for the left one.
    let width = rect.width
    let height = rect.height
    var path = Path()
    path.move(to: CGPoint(x: width, y: 0))
    path.addQuadCurve(to: CGPoint(x: width - fillet, y: fillet), control: CGPoint(x: width, y: fillet))
    path.addLine(to: CGPoint(x: corner, y: fillet))
    path.addQuadCurve(to: CGPoint(x: 0, y: fillet + corner), control: CGPoint(x: 0, y: fillet))
    path.addLine(to: CGPoint(x: 0, y: height - fillet - corner))
    path.addQuadCurve(to: CGPoint(x: corner, y: height - fillet), control: CGPoint(x: 0, y: height - fillet))
    path.addLine(to: CGPoint(x: width - fillet, y: height - fillet))
    path.addQuadCurve(to: CGPoint(x: width, y: height), control: CGPoint(x: width, y: height - fillet))
    path.closeSubpath()
    let mirrored =
      side == .left ? path.applying(CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -width, y: 0)) : path
    return mirrored.offsetBy(dx: rect.minX, dy: rect.minY)
  }
}
