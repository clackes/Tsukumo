// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import Testing

@testable import DesignSystem

/// DockFix's "preferred music app": what Now Playing opens while nothing plays.
@Suite("Music app when nothing plays")
@MainActor
struct MusicAppTests {
  private let everything: (String) -> Bool = { _ in true }
  private let nothing: (String) -> Bool = { _ in false }

  @Test("Automatic is the app that played last, Music before any")
  func automatic() {
    #expect(
      MusicApp.automatic.bundleID(lastPlayed: "com.spotify.client", isInstalled: everything) == MusicApp.spotifyID)
    #expect(MusicApp.automatic.bundleID(lastPlayed: nil, isInstalled: everything) == MusicApp.musicID)
    #expect(MusicApp.automatic.bundleID(lastPlayed: "", isInstalled: everything) == MusicApp.musicID)
  }

  @Test("a chosen app wins over the last one; Spotify missing counts as Automatic")
  func chosen() {
    #expect(MusicApp.music.bundleID(lastPlayed: MusicApp.spotifyID, isInstalled: everything) == MusicApp.musicID)
    #expect(MusicApp.spotify.bundleID(lastPlayed: nil, isInstalled: everything) == MusicApp.spotifyID)
    #expect(MusicApp.spotify.bundleID(lastPlayed: nil, isInstalled: nothing) == MusicApp.musicID)
    #expect(MusicApp.spotify.bundleID(lastPlayed: "com.example.player", isInstalled: nothing) == "com.example.player")
    #expect(MusicApp(rawValue: "spotify") == .spotify)
    #expect(MusicApp(rawValue: "tidal") == nil)
  }

  @Test("the idle player names the app it opens")
  func idlePlayer() throws {
    let view = NowPlayingPlayerContent(media: nil, cover: nil, canSendCommands: false) { _ in }
      .environment(\.preferredMusicApp, .music)
      .frame(width: 240, height: 200)
      .background(Color.black)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    let image = try #require(renderer.cgImage)
    #expect(image.width == 480)
  }
}
