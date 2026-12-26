// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import SwiftUI

/// `#RRGGBB` colours, as the settings and theme files keep them.
public enum HexColor {
  /// Red, green and blue, 0…1 each.
  public struct RGB: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
      self.red = red
      self.green = green
      self.blue = blue
    }
  }

  /// The red, green and blue of `#RRGGBB` or `RRGGBB`; nil if it is not one.
  public static func components(_ hex: String) -> RGB? {
    var text = hex.trimmingCharacters(in: .whitespaces)
    if text.hasPrefix("#") { text.removeFirst() }
    guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
    return RGB(
      red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
      blue: Double(value & 0xFF) / 255)
  }

  /// The colour written as `#RRGGBB` with capitals, or nil if it is not one.
  public static func normalized(_ hex: String) -> String? {
    components(hex).map { hexString(red: $0.red, green: $0.green, blue: $0.blue) }
  }

  /// The colour of `#RRGGBB` in sRGB; nil if it is not one.
  public static func cgColor(_ hex: String, alpha: Double = 1) -> CGColor? {
    components(hex).map { CGColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: alpha) }
  }

  public static func hexString(red: Double, green: Double, blue: Double) -> String {
    let channel = { (value: Double) in Int((min(max(value, 0), 1) * 255).rounded()) }
    return String(format: "#%02X%02X%02X", channel(red), channel(green), channel(blue))
  }

  public static func color(_ hex: String) -> Color? {
    components(hex).map { Color(.sRGB, red: $0.red, green: $0.green, blue: $0.blue) }
  }

  /// Whether text and lines on this colour should be light.
  public static func isDark(_ hex: String) -> Bool {
    components(hex).map { luminance($0) < 0.35 } ?? false
  }

  /// The colour, darkened as little as needed for white text to stay readable on it
  /// (WCAG's 4.5:1); nil if it is not one.
  public static func underWhiteText(_ hex: String) -> String? {
    guard var rgb = components(hex) else { return nil }
    while luminance(rgb) > 0.18 {
      rgb = RGB(red: rgb.red * 0.95, green: rgb.green * 0.95, blue: rgb.blue * 0.95)
    }
    return hexString(red: rgb.red, green: rgb.green, blue: rgb.blue)
  }

  /// Light enough to be read, as text, on the widgets' dark tiles (about WCAG's 4.5:1 on
  /// a gray of 15%).
  public static func isReadableOnDark(_ hex: String) -> Bool {
    components(hex).map { luminance($0) >= 0.22 } ?? false
  }

  /// W3C relative luminance.
  private static func luminance(_ rgb: RGB) -> Double {
    let linear = { (value: Double) in value <= 0.039_28 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear(rgb.red) + 0.7152 * linear(rgb.green) + 0.0722 * linear(rgb.blue)
  }
}
