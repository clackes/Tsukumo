// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import Testing

@testable import Dock

/// DockFix's hidden icon: a hidden app's icon faded, and in grey if chosen.
@Suite("Hidden apps' icons")
@MainActor
struct DockHiddenIconTests {
  private let running = [
    RunningApp(bundleID: "com.apple.Terminal", name: "Terminal", isActive: true),
    RunningApp(bundleID: "com.apple.Notes", name: "Notes", isHidden: true),
  ]

  private func tiles(_ marks: DockAppMarks) -> [String: DockTile] {
    let tiles = DockItems.tiles(
      items: [.app("com.apple.Terminal"), .runningApps, .trash], running: running, installedName: { $0 },
      marks: marks)
    return Dictionary(uniqueKeysWithValues: tiles.map { ($0.id, $0) })
  }

  @Test("half faded and in colour by default, as DockFix; kept within range")
  func defaults() throws {
    let settings = DockSettings()
    #expect(settings.hiddenIconOpacity == 0.5)
    #expect(!settings.hiddenIconGray)
    let old = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"marksHiddenApps": true}"#.utf8))
    #expect(old.hiddenIconOpacity == 0.5)
    #expect(!old.hiddenIconGray)
    let odd = try JSONDecoder().decode(
      DockSettings.self, from: Data(#"{"hiddenIconOpacity": 0, "hiddenIconGray": true}"#.utf8))
    #expect(odd.hiddenIconOpacity == DockSettings.iconOpacityRange.lowerBound)
    #expect(odd.hiddenIconGray)
  }

  @Test("only a hidden app's icon, and only while hidden apps are marked")
  func applied() {
    let marked = tiles(DockAppMarks(hidden: true, hiddenIconOpacity: 0.3, hiddenIconGray: true))
    #expect(marked["app:com.apple.Notes"]?.iconOpacity == 0.3)
    #expect(marked["app:com.apple.Notes"]?.iconIsGray == true)
    #expect(marked["app:com.apple.Terminal"]?.iconOpacity == 1)
    #expect(marked["app:com.apple.Terminal"]?.iconIsGray == false)
    let unmarked = tiles(DockAppMarks(hidden: false, hiddenIconOpacity: 0.3, hiddenIconGray: true))
    #expect(unmarked["app:com.apple.Notes"]?.iconOpacity == 1)
    #expect(unmarked["app:com.apple.Notes"]?.iconIsGray == false)
    var settings = DockSettings()
    settings.marksHiddenApps = true
    settings.hiddenIconGray = true
    #expect(settings.marks == DockAppMarks(hidden: true, hiddenIconOpacity: 0.5, hiddenIconGray: true))
  }

  @Test("the grey icon keeps each pixel's lightness and the icon's transparency")
  func grayscale() throws {
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let source = try #require(
      CGContext(
        data: nil, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    source.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
    source.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
    let red = try #require(source.makeImage())
    let gray = try #require(IconShapes.grayscale(red))
    #expect(gray.width == 4)
    #expect(gray.height == 2)
    let bytes = try pixels(gray)
    // Row 0, column 0: the red pixel, now grey at red's lightness; column 3: still clear.
    let red0 = Int(bytes[0])
    let green0 = Int(bytes[1])
    let blue0 = Int(bytes[2])
    #expect(bytes[3] == 255)
    #expect(abs(red0 - green0) <= 1 && abs(green0 - blue0) <= 1)
    #expect((40...120).contains(red0))
    #expect(bytes[3 * 4 + 3] == 0)
  }

  @Test("DockFix's hidden icon comes along")
  func imported() throws {
    let file = #"{"items": [], "theme": {"hiddenIcon": {"grayscale": true, "opacity": 0.3}}}"#
    let new = try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings
    #expect(new.hiddenIconOpacity == 0.3)
    #expect(new.hiddenIconGray)
  }

  private func pixels(_ image: CGImage) throws -> [UInt8] {
    var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
          bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      return true
    }
    try #require(drawn)
    return data
  }
}
