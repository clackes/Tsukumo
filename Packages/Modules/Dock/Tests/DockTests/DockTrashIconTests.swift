// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Testing

@testable import Dock

/// DockFix's Trash icon: a picture of the user's in place of Apple's, full or empty.
@Suite("Trash icon")
@MainActor
struct DockTrashIconTests {
  @Test("a picture chosen for the Trash is drawn, full or empty; without one, Apple's")
  func custom() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("tsk-trash-\(UUID().uuidString).png")
    defer { try? FileManager.default.removeItem(at: file) }
    let image = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
      NSColor.red.setFill()
      rect.fill()
      return true
    }
    let tiff = try #require(image.tiffRepresentation)
    let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
    try png.write(to: file)
    var cache = IconCache()
    _ = cache.configure(shape: .system, customIcons: [DockCustomIcons.trashKey: file.path])
    let emptyIcon = cache.trashIcon(full: false, pixels: 64)
    let fullIcon = cache.trashIcon(full: true, pixels: 64)
    let empty = try #require(emptyIcon)
    let full = try #require(fullIcon)
    #expect(try Self.center(empty) == Self.center(full))
    let red = try Self.center(empty)
    #expect(red[0] > 200 && red[1] < 60 && red[2] < 60)
    let changed = cache.configure(shape: .system, customIcons: [:])
    #expect(changed == [DockCustomIcons.trashKey])
  }

  /// The red, green and blue of the middle pixel.
  private static func center(_ image: CGImage) throws -> [UInt8] {
    var data = [UInt8](repeating: 0, count: 4)
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      let width = CGFloat(image.width)
      let height = CGFloat(image.height)
      context.draw(image, in: CGRect(x: -width / 2 + 0.5, y: -height / 2 + 0.5, width: width, height: height))
      return true
    }
    try #require(drawn)
    return Array(data.prefix(3))
  }
}
