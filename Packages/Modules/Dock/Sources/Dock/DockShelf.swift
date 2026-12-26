// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import QuartzCore

/// DockFix's 3D Shelf ("a glass floor, no panel"): the icons stand on a floor seen from
/// the front, as on Apple's Dock before Yosemite. Pure, so the shape can be tested.
struct DockShelfShape: Equatable {
  /// The floor's bounding box in the bar's view.
  let frame: CGRect
  /// How much shorter the back is than the front, at each end.
  let inset: Double
  let cornerRadius: Double

  /// The floor under a bar at `bar` (its rest rectangle, from the screen edge up). It is
  /// twice the padding deep, as DockFix's padding sets "how deep the floor is", so the
  /// icons' feet are halfway in; at that depth the sides have come in by less than the
  /// padding, and the first and last icon stay on the floor.
  init(bar: CGRect, padding: Double, corners: Double) {
    let depth = min(2 * padding, bar.height)
    frame = CGRect(x: bar.minX, y: bar.minY, width: bar.width, height: depth)
    inset = min(depth * 0.7, bar.width / 4)
    cornerRadius = min(corners, depth * 0.2)
  }

  /// The outline in the floor's own coordinates, y up: the front along the bottom, the
  /// shorter back along the top.
  var path: CGPath {
    let size = frame.size
    let points = [
      CGPoint(x: size.width, y: 0), CGPoint(x: size.width - inset, y: size.height),
      CGPoint(x: inset, y: size.height), CGPoint(x: 0, y: 0),
    ]
    let path = CGMutablePath()
    path.move(to: CGPoint(x: size.width / 2, y: 0))
    for (index, corner) in points.enumerated() {
      let next = index + 1 < points.count ? points[index + 1] : CGPoint(x: size.width / 2, y: 0)
      path.addArc(tangent1End: corner, tangent2End: next, radius: cornerRadius)
    }
    path.closeSubpath()
    return path
  }
}

extension DockLook {
  /// How much of the look's opacity the floor has at its front and at its back.
  static let shelfFront = 0.7
  static let shelfBack = 0.3

  /// The style drawn on `edge`. Icons can only stand on a floor at the bottom: on a side
  /// edge the shelf is the plain glass, as Apple's 3D Dock was flat there.
  func drawnStyle(on edge: DockEdge) -> DockBarStyle {
    style == .shelf && edge != .bottom ? .glass : style
  }

  /// The floor's colours, front and back: clear white without a tint, as DockFix's; a
  /// two-tone look runs from the first tint at the front into the second at the back.
  var shelfColors: (front: CGColor, back: CGColor) {
    let white = DockColor.RGB(red: 1, green: 1, blue: 1)
    let front = tint.flatMap(DockColor.components) ?? white
    let back = tint == nil ? front : tintEnd.flatMap(DockColor.components) ?? front
    return (
      CGColor(srgbRed: front.red, green: front.green, blue: front.blue, alpha: opacity * Self.shelfFront),
      CGColor(srgbRed: back.red, green: back.green, blue: back.blue, alpha: opacity * Self.shelfBack)
    )
  }

  /// The ink on a bar with a colour of its own (the solid style's tint, the shelf's
  /// floor), black or white; nil when it follows the appearance.
  func ownInk(on edge: DockEdge) -> CGColor? {
    switch drawnStyle(on: edge) {
    case .solid: tint.map { CGColor(gray: DockColor.isDark($0) ? 1 : 0, alpha: 1) }
    case .shelf: CGColor(gray: tint.map(DockColor.isDark) == true ? 1 : 0, alpha: 1)
    case .glass, .clear: nil
    }
  }
}

/// The floor's layers: the colour cut to the floor's outline, the light on its front
/// edge, and the look's border. Made only while the shelf is drawn.
@MainActor
final class DockShelfLayer {
  let layer = CALayer()
  private let floor = CAGradientLayer()
  private let outline = CAShapeLayer()
  private let light = CALayer()
  private let rim = CAShapeLayer()
  private var drawn: (shape: DockShelfShape, look: DockLook)?

  init(parent: CALayer) {
    layer.zPosition = DockBarView.backdropDepth
    floor.startPoint = CGPoint(x: 0.5, y: 0)
    floor.endPoint = CGPoint(x: 0.5, y: 1)
    floor.mask = outline
    light.backgroundColor = CGColor(gray: 1, alpha: 0.6)
    floor.addSublayer(light)
    rim.fillColor = nil
    rim.lineWidth = 1
    layer.addSublayer(floor)
    layer.addSublayer(rim)
    parent.insertSublayer(layer, at: 0)
  }

  func remove() { layer.removeFromSuperlayer() }

  /// Lays the floor out, inside the bar's transaction. During the magnification only
  /// its shape changes.
  func show(_ shape: DockShelfShape, look: DockLook) {
    if drawn?.shape != shape {
      layer.frame = shape.frame
      let path = shape.path
      floor.frame = layer.bounds
      outline.frame = layer.bounds
      outline.path = path
      rim.frame = layer.bounds
      rim.path = path
      light.frame = CGRect(x: 0, y: 0, width: shape.frame.width, height: 1.5)
    }
    if drawn?.look != look {
      let colors = look.shelfColors
      floor.colors = [colors.front, colors.back]
      light.opacity = Float(look.opacity)
      rim.strokeColor = look.border ? look.ownInk(on: .bottom)?.copy(alpha: 0.22) : nil
    }
    drawn = (shape, look)
  }
}

extension DockBarView {
  /// The bar's backdrop is under everything, also the marks behind an icon (at -1).
  static let backdropDepth: CGFloat = -2

  /// Draws the shelf's floor in place of the glass and the plate; false when the look
  /// draws those, and the floor is gone.
  func placeShelf(barRect: CGRect) -> Bool {
    guard content.look.drawnStyle(on: content.edge) == .shelf, let host = tilesHost.layer else {
      if let shelf {
        shelf.remove()
        self.shelf = nil
        plate.isHidden = false
      }
      return false
    }
    let floor = shelf ?? DockShelfLayer(parent: host)
    shelf = floor
    glass.isHidden = true
    plate.isHidden = true
    // The glass and the plate are set up again when the look leaves the shelf.
    appliedLook = nil
    floor.show(
      DockShelfShape(bar: barRect, padding: content.metrics.padding, corners: content.look.corners),
      look: content.look)
    return true
  }
}
