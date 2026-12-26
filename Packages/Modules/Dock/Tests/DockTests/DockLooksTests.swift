// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import Testing

@testable import Dock

/// Looks, themes, custom icons and the icon shape (phase 5).
@Suite("Dock looks, themes and icons")
@MainActor
struct DockLooksTests {
  private func decodeLook(_ json: String) throws -> DockLook {
    try JSONDecoder().decode(DockLook.self, from: Data(json.utf8))
  }

  @Test("colours: #RRGGBB read and written, anything else refused")
  func colours() throws {
    let red = try #require(DockColor.components("#FF0000"))
    #expect(red.red == 1 && red.green == 0 && red.blue == 0)
    #expect(DockColor.normalized("1e6fd9") == "#1E6FD9")
    #expect(DockColor.normalized("#12345") == nil)
    #expect(DockColor.normalized("#GGGGGG") == nil)
    #expect(DockColor.hexString(red: 1, green: 0.5, blue: 0) == "#FF8000")
    #expect(DockColor.hexString(red: 2, green: -1, blue: 0) == "#FF0000")
    #expect(DockColor.isDark("#2B2B2E"))
    #expect(!DockColor.isDark("#F2EFE9"))
    #expect(!DockColor.isDark("not a colour"))
  }

  @Test("a look: missing keys keep their default, numbers are clamped, a bad tint is dropped")
  func lookDecoding() throws {
    #expect(try decodeLook("{}") == DockLook())
    let look = try decodeLook(
      ##"{"style":"solid","tint":"#abcdef","opacity":0.1,"corners":99,"border":true,"iconShape":"circle"}"##)
    #expect(look.style == .solid)
    #expect(look.tint == "#ABCDEF")
    #expect(look.opacity == DockLook.opacityRange.lowerBound)
    #expect(look.corners == DockLook.cornerRange.upperBound)
    #expect(look.border)
    #expect(look.iconShape == .circle)
    let newer = try decodeLook(#"{"style":"hologram","tint":"blue","iconShape":"star"}"#)
    #expect(newer.style == .glass)
    #expect(newer.tint == nil)
    #expect(newer.iconShape == .system)
  }

  @Test("presets: the first is the default look; every preset and swatch is a valid colour")
  func presets() {
    #expect(DockLook.presets.first?.look == DockLook())
    for preset in DockLook.presets {
      #expect(preset.look == preset.look.clamped, "\(preset.name)")
    }
    for hex in DockLook.swatches {
      #expect(DockColor.normalized(hex) == hex)
    }
    #expect(Set(DockLook.presets.map(\.name)).count == DockLook.presets.count)
  }

  @Test("theme files: written and read back; other JSON is not a theme")
  func themeFiles() throws {
    let look = DockLook(style: .clear, tint: "#E0457B", opacity: 0.8, corners: 10, border: true)
    let data = try DockThemeFile(name: "Rose", look: look).encoded()
    let file = try #require(DockThemeFile.decode(data))
    #expect(file.look == look)
    #expect(file.name == "Rose")
    #expect(DockThemeFile.decode(Data(#"{"name":"x","look":{}}"#.utf8)) == nil)
    #expect(DockThemeFile.decode(Data(#"{"kind":"other","version":1,"name":"x","look":{}}"#.utf8)) == nil)
    #expect(DockThemeFile.decode(Data("not json".utf8)) == nil)
  }

  @Test("settings: phase 5 keys missing in older saves keep their defaults")
  func settingsDecoding() throws {
    let old = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"iconSize":60}"#.utf8))
    #expect(old.look == DockLook())
    #expect(old.customIcons.isEmpty)
    #expect(!old.showsPreviews)
    var settings = DockSettings()
    settings.look = DockLook(style: .solid, tint: "#2B2B2E")
    settings.customIcons = ["com.apple.Safari": "/tmp/safari.png"]
    settings.showsPreviews = true
    let decoded = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(decoded == settings)
  }

  @Test("icon cache: a new choice reports only the apps whose icons changed")
  func iconChoices() {
    var cache = IconCache()
    #expect(cache.configure(shape: .system, customIcons: ["a": "/1.png", "b": "/2.png"]) == ["a", "b"])
    #expect(cache.configure(shape: .system, customIcons: ["a": "/1.png", "b": "/3.png"]) == ["b"])
    #expect(cache.configure(shape: .circle, customIcons: ["b": "/3.png"]) == ["a"])
    #expect(cache.shape == .circle)
    #expect(cache.configure(shape: .circle, customIcons: ["b": "/3.png"]).isEmpty)
  }

  @Test("circle: the corners go, the middle stays, the size is kept; the own shape is untouched")
  func circleShape() throws {
    let canvas = try #require(IconCanvas(pixels: 64))
    canvas.context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
    canvas.context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    let square = try #require(canvas.context.makeImage())
    #expect(IconShapes.cut(square, to: .system) === square)
    let round = try #require(IconShapes.cut(square, to: .circle))
    #expect(round.width == 64 && round.height == 64)
    #expect(alpha(of: round, x: 32, y: 32) == 255)
    #expect(alpha(of: round, x: 8, y: 8) == 0)
    #expect(alpha(of: round, x: 2, y: 32) == 0)
    #expect(IconShapes.cut(nil, to: .circle) == nil)
  }

  @Test("custom icons: an image is copied under a new name each time; only copies are deleted")
  func customIconFiles() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("dock-icons-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let source = root.appendingPathComponent("mine.png")
    try pngData().write(to: source)
    let folder = root.appendingPathComponent("Icons")
    let first = try DockCustomIcons.store(source, bundleID: "com.example.App", in: folder)
    let second = try DockCustomIcons.store(source, bundleID: "com.example.App", in: folder)
    #expect(first != second)
    #expect(first.lastPathComponent.hasPrefix("com-example-App-"))
    #expect(first.pathExtension == "png")
    #expect(FileManager.default.fileExists(atPath: first.path))
    DockCustomIcons.remove(path: first.path, in: folder)
    #expect(!FileManager.default.fileExists(atPath: first.path))
    DockCustomIcons.remove(path: source.path, in: folder)
    #expect(FileManager.default.fileExists(atPath: source.path))
    let text = root.appendingPathComponent("note.png")
    try Data("not an image".utf8).write(to: text)
    #expect(throws: (any Error).self) { try DockCustomIcons.store(text, bundleID: "x", in: folder) }
  }

  @Test("previews: a window's shape fits the card, never larger than the window")
  func previewCards() {
    #expect(DockPreviews.cardSize(for: CGSize(width: 1600, height: 1000)) == CGSize(width: 220, height: 138))
    #expect(DockPreviews.cardSize(for: CGSize(width: 400, height: 1200)) == CGSize(width: 47, height: 140))
    #expect(DockPreviews.cardSize(for: CGSize(width: 120, height: 90)) == CGSize(width: 120, height: 90))
    #expect(DockPreviews.cardSize(for: .zero) == DockPreviews.cardSize)
  }

  @Test("previews: on-screen and minimised normal windows, not other desktops or tiny ones")
  func previewedWindows() {
    let size = CGSize(width: 800, height: 600)
    #expect(DockPreviews.isPreviewed(layer: 0, size: size, isOnScreen: true, isMinimized: false))
    #expect(DockPreviews.isPreviewed(layer: 0, size: size, isOnScreen: false, isMinimized: true))
    #expect(!DockPreviews.isPreviewed(layer: 0, size: size, isOnScreen: false, isMinimized: false))
    #expect(!DockPreviews.isPreviewed(layer: 3, size: size, isOnScreen: true, isMinimized: false))
    #expect(
      !DockPreviews.isPreviewed(layer: 0, size: CGSize(width: 60, height: 600), isOnScreen: true, isMinimized: false))
  }

  private func alpha(of image: CGImage, x column: Int, y row: Int) -> UInt8 {
    var pixel = [UInt8](repeating: 0, count: 4)
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    pixel.withUnsafeMutableBytes { buffer in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return }
      context.draw(image, in: CGRect(x: -column, y: -row, width: image.width, height: image.height))
    }
    return pixel[3]
  }

  private func pngData() throws -> Data {
    let canvas = try #require(IconCanvas(pixels: 16))
    canvas.fillBody(CGColor(srgbRed: 0, green: 0.5, blue: 1, alpha: 1))
    let image = try #require(canvas.context.makeImage())
    let rep = NSBitmapImageRep(cgImage: image)
    return try #require(rep.representation(using: .png, properties: [:]))
  }
}
