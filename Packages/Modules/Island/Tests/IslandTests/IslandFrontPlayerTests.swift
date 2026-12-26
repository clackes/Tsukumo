// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MediaKit
import Testing

@testable import Island

/// NotchNook's "hide Now Playing while the playing app is in front".
@Suite("Island front player")
@MainActor
struct IslandFrontPlayerTests {
  private func model(player: String, front: String?, hides: Bool) -> IslandModel {
    let model = IslandModel()
    model.media = NowPlaying(
      title: "Song", artist: "Artist", album: "Album", isPlaying: true, duration: 200, position: 10,
      updatedAt: Date(), bundleID: player)
    model.frontAppID = front
    model.hidesMusicInFront = hides
    return model
  }

  @Test("off by default: the music stays, whatever is in front")
  func defaults() {
    #expect(IslandModel().hidesMusicInFront == false)
    let shown = model(player: "com.spotify.client", front: "com.spotify.client", hides: false)
    #expect(!shown.musicHiddenInFront)
    #expect(shown.announcesTracks)
  }

  @Test("on: hidden only while the player itself is in front")
  func hides() {
    #expect(model(player: "com.spotify.client", front: "com.spotify.client", hides: true).musicHiddenInFront)
    #expect(!model(player: "com.spotify.client", front: "com.apple.Safari", hides: true).musicHiddenInFront)
    #expect(!model(player: "com.spotify.client", front: nil, hides: true).musicHiddenInFront)
    #expect(!model(player: "", front: "", hides: true).musicHiddenInFront)
  }

  @Test("a new track is not announced while its player is in front")
  func announces() {
    #expect(!model(player: "com.apple.Music", front: "com.apple.Music", hides: true).announcesTracks)
    #expect(model(player: "com.apple.Music", front: "com.apple.Finder", hides: true).announcesTracks)
    let quiet = model(player: "com.apple.Music", front: "com.apple.Finder", hides: true)
    quiet.showTrackChanges = false
    #expect(!quiet.announcesTracks)
  }
}
