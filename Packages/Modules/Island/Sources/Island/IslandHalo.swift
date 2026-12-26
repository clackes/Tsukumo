// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import QuartzCore

/// Pure blur of what is behind, with no tint or reflections.
///
/// `NSVisualEffectView` always adds color and saturation to the material; here
/// the bare blur is needed, which Core Animation offers only with private classes
/// (`CABackdropLayer` and `CAFilter`). If they are missing the view stays empty: the island
/// works the same, without the glow.
final class HaloBlurView: NSView {
  private let maskLayer = CALayer()
  private let margin: CGFloat
  private var drawnRadius: CGFloat?

  /// `margin` is the width of the fade around the island; `radius` the radius of its corners.
  init(frame: CGRect, margin: CGFloat, radius: CGFloat) {
    self.margin = margin
    super.init(frame: frame)
    guard let backdrop = Self.makeBackdrop(radius: 16) else { return }
    layer = backdrop
    wantsLayer = true
    draw(radius: radius)
    backdrop.mask = maskLayer
    fitMask(to: bounds)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  /// The mask for these corners: again only when the user changes them.
  func draw(radius: CGFloat) {
    guard radius != drawnRadius else { return }
    drawnRadius = radius
    let scale: CGFloat = 2
    let inset = margin + radius
    let side = inset * 2 + 2
    maskLayer.contents = Self.makeMask(side: side, margin: margin, radius: radius, scale: scale)
    // Nine parts: corners and faded edges stay as drawn, the center stretches.
    let unit = inset / side
    maskLayer.contentsCenter = CGRect(x: unit, y: unit, width: 1 - unit * 2, height: 1 - unit * 2)
    maskLayer.contentsScale = scale
  }

  /// To call on every change of the shape: a view hosting its
  /// own layer does not receive `layout()`, so the mask does not adapt by itself.
  /// `area` is the glow around the shape, which moves inside a window that stands still.
  func fitMask(to area: CGRect) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    // The mask protrudes above the window by a margin: the top fade
    // stays off screen and the blur is full up to the top edge.
    // On the sides the fillet is removed: the solid part of the mask coincides with the
    // island's body, so the fade is equally wide on the sides and bottom.
    let shoulder = IslandGeometry.shoulderRadius
    maskLayer.frame = CGRect(
      x: area.minX + shoulder, y: area.minY, width: max(area.width - shoulder * 2, 0),
      height: area.height + margin
    )
    CATransaction.commit()
  }

  /// Solid rounded rectangle fading to zero within `margin`, without steps.
  private static func makeMask(side: CGFloat, margin: CGFloat, radius: CGFloat, scale: CGFloat) -> CGImage? {
    let pixels = Int((side * scale).rounded())
    guard
      let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    else { return nil }
    context.scaleBy(x: scale, y: scale)
    let body = CGRect(x: margin, y: margin, width: side - margin * 2, height: side - margin * 2)
    let path = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)
    let black = CGColor(gray: 0, alpha: 1)
    context.setFillColor(black)
    // Three glows of increasing extent: full near the island, then a long tail
    // that reaches zero before the window's edge, so no cut is visible.
    for blur in [margin * 0.25, margin * 0.5, margin * 0.8] {
      context.setShadow(offset: .zero, blur: blur * scale, color: black)
      context.addPath(path)
      context.fillPath()
    }
    return context.makeImage()
  }

  private static func makeBackdrop(radius: CGFloat) -> CALayer? {
    let makeFilter = NSSelectorFromString("filterWithType:")
    guard let layerClass = NSClassFromString("CABackdropLayer") as? CALayer.Type,
      let filterClass = NSClassFromString("CAFilter") as? NSObject.Type,
      filterClass.responds(to: makeFilter),
      let filter = filterClass.perform(makeFilter, with: "gaussianBlur")?.takeUnretainedValue() as? NSObject
    else { return nil }
    let layer = layerClass.init()
    guard layer.responds(to: NSSelectorFromString("setWindowServerAware:")) else { return nil }
    filter.setValue(radius, forKey: "inputRadius")
    layer.filters = [filter]
    // Without this the layer blurs only our window's content, that is nothing.
    layer.setValue(true, forKey: "windowServerAware")
    return layer
  }
}
