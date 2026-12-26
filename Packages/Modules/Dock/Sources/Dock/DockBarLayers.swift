// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import QuartzCore

/// Maps "along the bar" (main) and "away from the edge" (cross) to the view. Along a
/// side edge the bar runs from top to bottom, as Apple's Dock does.
struct DockAxes {
  let edge: DockEdge
  let bounds: CGRect

  var mainLength: Double { edge == .bottom ? bounds.width : bounds.height }

  func rect(main: Double, cross: Double, length: Double, thickness: Double) -> CGRect {
    switch edge {
    case .bottom:
      CGRect(x: main, y: cross, width: length, height: thickness)
    case .left:
      CGRect(x: cross, y: bounds.height - main - length, width: thickness, height: length)
    case .right:
      CGRect(x: bounds.width - cross - thickness, y: bounds.height - main - length, width: thickness, height: length)
    }
  }

  /// A point at `main` along the bar and `cross` away from the edge.
  func point(main: Double, cross: Double) -> CGPoint {
    switch edge {
    case .bottom: CGPoint(x: main, y: cross)
    case .left: CGPoint(x: cross, y: bounds.height - main)
    case .right: CGPoint(x: bounds.width - cross, y: bounds.height - main)
    }
  }

  func main(of point: CGPoint) -> Double {
    edge == .bottom ? point.x : bounds.height - point.y
  }

  /// How far `point` is from the screen edge, across the bar.
  func cross(of point: CGPoint) -> Double {
    switch edge {
    case .bottom: point.y
    case .left: point.x
    case .right: bounds.width - point.x
    }
  }

  /// The translation that lifts a tile away from the edge, for the bounce.
  var liftKeyPath: String { edge == .bottom ? "transform.translation.y" : "transform.translation.x" }
  var liftSign: Double { edge == .right ? -1 : 1 }
}

/// Where an open app's mark goes, along the bar (`main`) and away from the edge
/// (`cross`), in each of DockFix's styles. The dot, ring, bar and picture sit between
/// the edge and the icon; the plate is behind the icon, a little larger, and so is the
/// card, which also reaches down to the edge.
struct IndicatorShape: Equatable {
  var main: Double
  var cross: Double
  var length: Double
  var thickness: Double
  var cornerRadius: Double
  /// An outline (the ring) rather than a fill.
  var isOutline = false
  /// Behind the icon (the plate, the card) rather than beside it.
  var isBehind = false
  /// Filled more than a plate and outlined (the card).
  var isCard = false

  /// How much the plate reaches past the icon on each side, at most: less when tiles
  /// are closer, so neighbouring plates never touch.
  static let plateMargin = 2.5
  /// How much fainter the plate is than a dot of the same colour (0.14 at the mark's
  /// usual 75%).
  static let plateShare = 0.14 / 0.75
  /// The card's fill and outline against a dot of the same colour: twice the plate's,
  /// and half the dot's.
  static let cardShare = 2 * plateShare
  static let cardEdgeShare = 0.5
  /// The room left between the card's foot and the bar's edge.
  static let cardFoot = 2.0

  /// The mark for an icon at `main`…`main + length` along the bar, `size` across,
  /// starting `padding` from the edge; nil for none. `scale` enlarges the dot, the
  /// ring, the bar and the picture (the front app's mark), never the plate or the card.
  static func make(
    _ style: DockIndicator, main: Double, length: Double, size: Double, padding: Double, scale: Double = 1,
    spacing: Double = 6
  ) -> IndicatorShape? {
    let center = main + length / 2
    let below = padding / 2
    switch style {
    case .none:
      return nil
    case .dot:
      let side = 4 * scale
      return IndicatorShape(
        main: center - side / 2, cross: below - side / 2, length: side, thickness: side, cornerRadius: side / 2)
    case .ring:
      let side = 5 * scale
      return IndicatorShape(
        main: center - side / 2, cross: below - side / 2, length: side, thickness: side, cornerRadius: side / 2,
        isOutline: true)
    case .bar:
      let width = max(8, (length * 0.3).rounded()) * scale
      let thickness = 3 * scale
      return IndicatorShape(
        main: center - width / 2, cross: below - thickness / 2, length: width, thickness: thickness,
        cornerRadius: thickness / 2)
    case .plate:
      let margin = min(plateMargin, max(0, spacing / 2 - 0.5), padding)
      return IndicatorShape(
        main: main - margin, cross: padding - margin, length: length + 2 * margin, thickness: size + 2 * margin,
        cornerRadius: (size + 2 * margin) * 0.24, isBehind: true)
    case .card:
      let margin = min(plateMargin, max(0, spacing / 2 - 0.5), padding)
      let foot = min(cardFoot, padding - margin)
      return IndicatorShape(
        main: main - margin, cross: foot, length: length + 2 * margin, thickness: padding + size + margin - foot,
        cornerRadius: (size + 2 * margin) * 0.16, isBehind: true, isCard: true)
    case .image:
      let side = 8 * scale
      return IndicatorShape(
        main: center - side / 2, cross: below - side / 2, length: side, thickness: side, cornerRadius: 0)
    }
  }
}

/// How large the names shown on hover are, as DockFix's label sizes.
enum DockTitleSize: String, Codable, CaseIterable, Sendable {
  case small, medium, large

  var points: CGFloat {
    switch self {
    case .small: 11
    case .medium: 13
    case .large: 15
    }
  }
}

/// The layers of one tile: the icon (or the divider's line), the running dot and the
/// badge, which sits on the icon so it bounces and hides with it.
@MainActor
final class TileLayers {
  let icon = CALayer()
  let dot = CALayer()
  let badge = CALayer()
  let badgeText = CATextLayer()
  /// Size of the image the icon layer holds, in pixels; 0 before the first one.
  var imagePixels: CGFloat = 0
  /// The badge's text and height drawn last: the text is set again only when they change.
  var badgeDrawn: (text: String, height: Int)?

  init(parent: CALayer) {
    icon.contentsGravity = .resizeAspect
    icon.minificationFilter = .trilinear
    icon.actions = TileLayers.noActions
    dot.cornerRadius = 2
    dot.contentsGravity = .resizeAspect
    dot.minificationFilter = .trilinear
    dot.actions = TileLayers.noActions
    badge.backgroundColor = CGColor(srgbRed: 1, green: 0.23, blue: 0.19, alpha: 1)
    badge.actions = TileLayers.noActions
    badge.isHidden = true
    badgeText.actions = TileLayers.noActions
    badgeText.alignmentMode = .center
    badge.addSublayer(badgeText)
    icon.addSublayer(badge)
    parent.addSublayer(icon)
    parent.addSublayer(dot)
  }

  func remove() {
    icon.removeFromSuperlayer()
    dot.removeFromSuperlayer()
  }

  /// Shows the open app's mark in `frame`: filled, outlined, as a faint plate or a
  /// card, or as `picture` in its own colours at the mark's opacity.
  func showIndicator(_ shape: IndicatorShape, frame: CGRect, color: CGColor, picture: CGImage? = nil) {
    dot.isHidden = false
    dot.frame = frame
    dot.cornerRadius = shape.cornerRadius
    dot.zPosition = shape.isBehind ? -1 : 0
    dot.contents = picture
    dot.opacity = picture == nil ? 1 : Float(color.alpha)
    let edge = shape.isCard ? color.copy(alpha: color.alpha * IndicatorShape.cardEdgeShare) : color
    let isOutlined = picture == nil && (shape.isOutline || shape.isCard)
    dot.borderColor = isOutlined ? edge : nil
    dot.borderWidth = isOutlined ? 1 : 0
    let share = shape.isCard ? IndicatorShape.cardShare : shape.isBehind ? IndicatorShape.plateShare : 1
    dot.backgroundColor = shape.isOutline || picture != nil ? nil : color.copy(alpha: color.alpha * share)
  }

  /// Layout moves layers directly; implicit animations would lag behind the pointer.
  static let noActions: [String: any CAAction] = [
    "position": NSNull(), "bounds": NSNull(), "frame": NSNull(), "contents": NSNull(), "opacity": NSNull(),
    "hidden": NSNull(), "backgroundColor": NSNull(),
  ]
}

/// The launch bounce, measured on DockFix at 60 fps (RESEARCH-NOTCHNOOK-DOCKFIX.md):
/// one jump of 0.57 of the tile's size, about 230 ms up eased out, a short hang, about
/// 230 ms down gaining speed. Core Animation plays it in the render server; the jump is
/// added again at its end for as long as the app is still launching.
@MainActor
enum Bounce {
  static let key = "bounce"
  static let duration = 0.52

  static func animation(keyPath: String, height: Double) -> CAKeyframeAnimation {
    let jump = CAKeyframeAnimation(keyPath: keyPath)
    jump.values = [0, height, height, 0]
    jump.keyTimes = [0, 0.44, 0.56, 1]
    jump.timingFunctions = [
      CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .linear),
      CAMediaTimingFunction(name: .easeIn),
    ]
    jump.duration = duration
    jump.isAdditive = true
    jump.isRemovedOnCompletion = true
    return jump
  }
}

/// Receives the end of a jump; Core Animation calls it on the main thread.
final class BounceDelegate: NSObject, CAAnimationDelegate {
  private let onEnd: @MainActor () -> Void

  init(onEnd: @escaping @MainActor () -> Void) {
    self.onEnd = onEnd
  }

  func animationDidStop(_ animation: CAAnimation, finished: Bool) {
    guard finished else { return }
    let onEnd = onEnd
    MainActor.assumeIsolated { onEnd() }
  }
}

/// The name above the tile under the pointer.
@MainActor
final class TitleBadge {
  let layer = CALayer()
  private let text = CATextLayer()
  /// DockFix's label sizes; 13 pt (medium) as before.
  var nameSize = DockTitleSize.medium
  private var font: NSFont { NSFont.systemFont(ofSize: nameSize.points, weight: .medium) }

  init(parent: CALayer) {
    layer.cornerRadius = 7
    layer.backgroundColor = NSColor(white: 0.1, alpha: 0.78).cgColor
    layer.actions = TileLayers.noActions
    layer.isHidden = true
    text.actions = TileLayers.noActions
    text.alignmentMode = .center
    text.truncationMode = .end
    layer.addSublayer(text)
    parent.addSublayer(layer)
  }

  /// The badge's size for `title`.
  func size(for title: String) -> CGSize {
    let width = (title as NSString).size(withAttributes: [.font: font]).width
    return CGSize(width: min(ceil(width) + 20, 260), height: (nameSize.points + 11).rounded())
  }

  func show(_ title: String, centeredAt center: CGPoint, scale: CGFloat) {
    let size = size(for: title)
    layer.frame = CGRect(
      x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    text.contentsScale = scale
    let font = font
    text.string = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: NSColor.white])
    let lineHeight = ceil(font.ascender - font.descender)
    text.frame = CGRect(x: 10, y: (size.height - lineHeight) / 2, width: size.width - 20, height: lineHeight)
    layer.isHidden = false
  }

  func hide() { layer.isHidden = true }
}

/// A tile as VoiceOver (and the agent's Accessibility probe) sees it.
final class TileElement: NSAccessibilityElement {
  var onPress: (@MainActor () -> Void)?
  /// The tile's context menu, for VoiceOver's "show menu" (VO-Shift-M).
  var onShowMenu: (@MainActor () -> Bool)?

  override func accessibilityPerformPress() -> Bool {
    guard let onPress else { return false }
    MainActor.assumeIsolated { onPress() }
    return true
  }

  override func accessibilityPerformShowMenu() -> Bool {
    guard let onShowMenu else { return false }
    return MainActor.assumeIsolated { onShowMenu() }
  }
}
