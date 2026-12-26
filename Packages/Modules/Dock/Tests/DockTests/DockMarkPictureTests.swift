// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Testing

@testable import Dock

/// DockFix's Card and Image marks.
@Suite("Card and Image marks")
@MainActor
struct DockMarkPictureTests {
  private let ink = CGColor(gray: 1, alpha: 0.75)

  private func shape(_ style: DockIndicator, scale: Double = 1, spacing: Double = 6) throws -> IndicatorShape {
    try #require(
      IndicatorShape.make(style, main: 100, length: 52, size: 52, padding: 10, scale: scale, spacing: spacing))
  }

  /// A red picture twice as wide as tall, in a folder of its own.
  private func picture() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let rep = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    let url = folder.appendingPathComponent("mark.png")
    try #require(rep.representation(using: .png, properties: [:])).write(to: url)
    return url
  }

  @Test("the card stands behind the icon from the bar's edge to just past the icon, whatever the size")
  func card() throws {
    let card = try shape(.card)
    #expect(card.isBehind && card.isCard)
    #expect(card.main == 97.5 && card.length == 57)
    #expect(card.cross == IndicatorShape.cardFoot)
    #expect(card.cross + card.thickness == 64.5)
    #expect(try shape(.card, scale: 1.5) == card)
    // Closer tiles: neighbouring cards still do not touch.
    #expect(try shape(.card, spacing: 2).length < 52 + 2)
  }

  @Test("the picture is centred where the dot is, and grows with the mark")
  func image() throws {
    let image = try shape(.image)
    #expect(image.length == 8 && image.thickness == 8 && !image.isBehind)
    #expect(image.main + image.length / 2 == 126 && image.cross + image.thickness / 2 == 5)
    #expect(try shape(.image, scale: 2).length == 16)
  }

  @Test("the layer: a card filled and outlined, a picture at the mark's opacity, then a dot with neither")
  func layers() throws {
    let host = CALayer()
    let layers = TileLayers(parent: host)
    let frame = CGRect(x: 0, y: 0, width: 8, height: 8)
    layers.showIndicator(try shape(.card), frame: frame, color: ink)
    #expect(layers.dot.zPosition == -1 && layers.dot.borderWidth == 1)
    #expect(abs(Double(layers.dot.backgroundColor?.alpha ?? 0) - 0.28) < 0.001)
    var cache = DockMarkPicture()
    let picture = cache.picture(at: try picture().path)
    #expect(picture != nil)
    layers.showIndicator(try shape(.image), frame: frame, color: ink, picture: picture)
    #expect(layers.dot.contents != nil && layers.dot.opacity == 0.75)
    #expect(layers.dot.backgroundColor == nil && layers.dot.borderWidth == 0)
    layers.showIndicator(try shape(.dot), frame: frame, color: ink)
    #expect(layers.dot.contents == nil && layers.dot.opacity == 1)
    #expect(layers.dot.backgroundColor == ink)
  }

  @Test("the backdrop is under the marks behind an icon, also when it is a solid colour")
  func depth() throws {
    let view = DockBarView(frame: .zero)
    let layers = TileLayers(parent: CALayer())
    layers.showIndicator(try shape(.plate), frame: .zero, color: ink)
    #expect(view.plate.zPosition < layers.dot.zPosition)
  }

  @Test("the picture keeps its proportions; a missing file gives none, so the mark is a dot")
  func loading() throws {
    var cache = DockMarkPicture()
    let image = try #require(cache.picture(at: try picture().path))
    #expect(abs(Double(image.width) / Double(image.height) - 2) < 0.05)
    #expect(cache.picture(at: "/nowhere/mark.png") == nil)
    #expect(cache.picture(at: nil) == nil)
  }

  @Test("the picture is saved with the dock but never leaves in a theme or a profile file")
  func files() throws {
    var settings = DockSettings()
    settings.look.indicator = .image
    settings.look.markImage = "/Users/someone/mark.png"
    settings.customIcons = ["a": "/a.png"]
    #expect(settings.pictureFiles == ["/a.png", "/Users/someone/mark.png"])
    #expect(try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings)) == settings)
    let theme = try DockThemeFile(name: "Mine", look: settings.look).encoded()
    #expect(String(bytes: theme, encoding: .utf8)?.contains("someone") == false)
    #expect(DockThemeFile.decode(theme)?.look.indicator == .image)
    let profile = DockProfile(id: UUID(), name: "Mine", items: [], settings: settings)
    #expect(DockProfileFile(profile: profile).settings.look.markImage == nil)
    let planted = Data(#"{"kind":"tsukumo.dock.theme","version":1,"name":"x","look":{"markImage":"/etc/x"}}"#.utf8)
    #expect(DockThemeFile.decode(planted)?.look.markImage == nil)
    #expect(DockLook(style: .clear).keepingPicture(of: settings.look).markImage == settings.look.markImage)
  }

  @Test("the picture's row shows only while a mark in use is the Image one")
  func row() {
    var settings = DockSettings()
    #expect(!settings.usesMarkPicture)
    settings.look.frontMark.style = .image
    #expect(!settings.usesMarkPicture)
    settings.marksFrontApp = true
    #expect(settings.usesMarkPicture)
  }

  @Test("DockFix's Card (its \"plate\") and Image come along; the picture chosen here stays")
  func imported() throws {
    var settings = DockSettings()
    settings.look.markImage = "/mark.png"
    let file = #"""
      {"items": [], "theme": {"indicator": {"style": "plate"}, "frontmostIndicator": {"style": "image"}}}
      """#
    let look = try #require(DockFixImport.read(Data(file.utf8), over: settings)).settings.look
    #expect(look.indicator == .card)
    #expect(look.frontMark.style == .image)
    #expect(look.markImage == "/mark.png")
  }
}
