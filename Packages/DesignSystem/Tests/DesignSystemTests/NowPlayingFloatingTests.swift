// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import MediaKit
import SwiftUI
import Testing

@testable import DesignSystem

@Suite("Floating player")
@MainActor
struct NowPlayingFloatingTests {
  private let song = NowPlaying(
    title: "Song", artist: "Artist", album: "Album", isPlaying: true, duration: nil, position: nil,
    updatedAt: Date(timeIntervalSinceReferenceDate: 0), bundleID: "com.apple.Music")

  @Test("DockFix's two shapes, by their saved names")
  func layouts() {
    #expect(NowPlayingFloatingLayout(rawValue: "pill") == .pill)
    #expect(NowPlayingFloatingLayout(rawValue: "card") == .card)
    #expect(NowPlayingFloatingLayout.pill.size.width > NowPlayingFloatingLayout.pill.size.height * 4)
    #expect(NowPlayingFloatingLayout.card.size.height > NowPlayingFloatingLayout.card.size.width)
  }

  @Test("the pill is drawn at its size, round at the ends")
  func pillShape() throws {
    let view = NowPlayingFloatingContent(
      layout: .pill, media: song, cover: nil, canSendCommands: true, send: { _ in }, onClose: {})
    let renderer = ImageRenderer(content: view)
    renderer.scale = 1
    let image = try #require(renderer.nsImage)
    let tiff = try #require(image.tiffRepresentation)
    let rep = try #require(NSBitmapImageRep(data: tiff))
    #expect(rep.pixelsWide == 320)
    #expect(rep.pixelsHigh == 64)
    #expect((rep.colorAt(x: 1, y: 1)?.alphaComponent ?? 1) < 0.1)
    #expect((rep.colorAt(x: 160, y: 32)?.alphaComponent ?? 0) > 0.9)
  }
}
