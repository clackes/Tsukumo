// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import Testing

@testable import Dock

/// DockFix's tile corners: one radius for the widgets' tiles and the drawn plates.
@Suite("Tile corners")
@MainActor
struct DockTileCornersTests {
  @Test("none by default; saved with the look, kept in range")
  func coding() throws {
    #expect(DockLook().tileCorners == nil)
    var look = DockLook()
    look.tileCorners = 9
    let data = try JSONEncoder().encode(look)
    #expect(try JSONDecoder().decode(DockLook.self, from: data).tileCorners == 9)
    let old = try JSONDecoder().decode(DockLook.self, from: Data("{}".utf8))
    #expect(old.tileCorners == nil)
    let round = try JSONDecoder().decode(DockLook.self, from: Data(#"{"tileCorners": 80}"#.utf8))
    #expect(round.tileCorners == 26)
  }

  @Test("the plates' share and the widgets' radius follow the standard tile")
  func scaled() {
    var settings = DockSettings()
    #expect(settings.plateCorner == nil && settings.widgetCorner == nil)
    settings.look.tileCorners = 13
    settings.iconSize = 52
    #expect(settings.plateCorner == 0.25)
    #expect(settings.widgetCorner == 19)
    let content = DockBarView.Content(
      settings: settings, tiles: [], metrics: settings.metrics(), launching: [], trashIsFull: false)
    #expect(content.widgetCorner == 19)
  }

  @Test("a square plate fills its corner, a round one leaves it empty")
  func plates() throws {
    let square = try #require(DockLink.image(address: "https://example.com", pixels: 128, corner: 0))
    let round = try #require(DockLink.image(address: "https://example.com", pixels: 128, corner: 0.4))
    let apple = try #require(DockLink.image(address: "https://example.com", pixels: 128))
    // Just inside the body's top-left corner (the body starts 100/1024 in).
    #expect(try Self.alpha(square, x: 14, y: 14) > 200)
    #expect(try Self.alpha(round, x: 14, y: 14) < 30)
    #expect(try Self.alpha(apple, x: 14, y: 14) < 30)
    // The middle of the plate is drawn whatever the corners.
    #expect(try Self.alpha(round, x: 64, y: 30) > 200)
    let folder = try #require(DockAppFolder.image(icons: [], pixels: 128, corner: 0))
    #expect(try Self.alpha(folder, x: 14, y: 14) > 50)
  }

  @Test("DockFix's tile corners come along")
  func imported() throws {
    let file = #"{"items": [], "theme": {"tileCornerRadius": 10}}"#
    let look = try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings.look
    #expect(look.tileCorners == 10)
  }

  /// The alpha at a pixel, counted from the top left.
  private static func alpha(_ image: CGImage, x column: Int, y row: Int) throws -> UInt8 {
    let context = try #require(
      CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let data = try #require(context.data)
    return data.load(fromByteOffset: (row * image.width + column) * 4 + 3, as: UInt8.self)
  }
}
