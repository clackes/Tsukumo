// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MediaKit
import ModuleKit
import SwiftUI
import Testing

@testable import DesignSystem

/// DockFix's Now Playing styles: its cover's colours, or the widgets' glass.
@Suite("Now Playing glass")
@MainActor
struct NowPlayingGlassTests {
  @Test("album colours by default; Glass sits on the widgets' white")
  func background() throws {
    let album = try Self.edgeColor(glass: false)
    #expect(album[2] > album[0] + 60)
    let glass = try Self.edgeColor(glass: true)
    #expect(glass.allSatisfy { $0 > 230 })
  }

  /// The red, green and blue at the middle of the tile's left edge, inside its corners,
  /// with the widgets' background fully white.
  private static func edgeColor(glass: Bool) throws -> [Int] {
    let media = NowPlaying(
      title: "Song", artist: "Artist", album: "", isPlaying: false, duration: 200, position: 20,
      updatedAt: Date(timeIntervalSinceReferenceDate: 0), bundleID: "com.apple.Music")
    let tile = NowPlayingTile(media: media, artwork: nil, canSendCommands: false, size: .wide) { _ in }
      .frame(width: 160, height: 76)
      .environment(\.widgetPresentation, .ambient)
      .environment(\.widgetBackgroundOpacity, 1)
      .environment(\.nowPlayingGlass, glass)
    let renderer = ImageRenderer(content: tile)
    renderer.scale = 1
    let image = try #require(renderer.cgImage)
    let context = try #require(
      CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let data = try #require(context.data)
    let offset = (image.height / 2 * image.width + 3) * 4
    return (0..<3).map { Int(data.load(fromByteOffset: offset + $0, as: UInt8.self)) }
  }
}
