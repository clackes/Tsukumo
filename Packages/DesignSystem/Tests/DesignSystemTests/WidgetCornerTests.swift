// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import Testing

@testable import DesignSystem

/// The widgets' corners follow the environment (the dock's tile corners).
@Suite("Widget corners")
@MainActor
struct WidgetCornerTests {
  @Test("a square surface fills its corner, a round one leaves it empty")
  func surface() throws {
    #expect(try Self.cornerAlpha(radius: 0) > 200)
    #expect(try Self.cornerAlpha(radius: 30) < 30)
    #expect(try Self.cornerAlpha(radius: nil) < 30)
  }

  /// The alpha one point inside a white 76 pt surface's top-left corner.
  private static func cornerAlpha(radius: CGFloat?) throws -> UInt8 {
    let surface = Color.clear.modifier(WidgetSurface()).environment(\.widgetBackgroundOpacity, 1)
    let view = Group {
      if let radius {
        surface.environment(\.widgetCornerRadius, radius)
      } else {
        surface
      }
    }
    .frame(width: 76, height: 76)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 1
    let image = try #require(renderer.cgImage)
    let context = try #require(
      CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let data = try #require(context.data)
    return data.load(fromByteOffset: (1 * image.width + 1) * 4 + 3, as: UInt8.self)
  }
}
