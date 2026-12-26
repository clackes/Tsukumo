// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import MediaKit
import SwiftUI
import Testing

@testable import DesignSystem

@Suite("Full-screen player")
@MainActor
struct NowPlayingFullScreenTests {
  private let song = NowPlaying(
    title: "Song", artist: "Artist", album: "Album", isPlaying: true, duration: 200, position: 10,
    updatedAt: Date(timeIntervalSinceReferenceDate: 0), bundleID: "com.apple.Music")

  @Test("Space plays and pauses, Esc closes, the arrows skip, other keys do nothing")
  func keys() {
    #expect(NowPlayingFullScreenKey.action(keyCode: 49) == .command(.togglePlayPause))
    #expect(NowPlayingFullScreenKey.action(keyCode: 53) == .close)
    #expect(NowPlayingFullScreenKey.action(keyCode: 123) == .command(.previous))
    #expect(NowPlayingFullScreenKey.action(keyCode: 124) == .command(.next))
    #expect(NowPlayingFullScreenKey.action(keyCode: 0) == nil)
  }

  @Test("it draws at the size it is given, with a track or without")
  func drawn() throws {
    for media in [song, nil] {
      let view = NowPlayingFullScreenContent(
        media: media, cover: nil, canSendCommands: true, send: { _ in }, onClose: {}
      )
      .frame(width: 1280, height: 800)
      let renderer = ImageRenderer(content: view)
      renderer.scale = 1
      let image = try #require(renderer.nsImage)
      let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
      #expect(rep.pixelsWide == 1280)
      #expect(rep.pixelsHigh == 800)
    }
  }

  @Test("the window takes keys and forwards them")
  func window() {
    let window = NowPlayingFullScreenWindow(
      contentRect: .init(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless], backing: .buffered,
      defer: true)
    var got: [NowPlayingFullScreenKey] = []
    window.onKey = { got.append($0) }
    #expect(window.canBecomeKey)
    window.cancelOperation(nil)
    #expect(got == [.close])
  }
}
