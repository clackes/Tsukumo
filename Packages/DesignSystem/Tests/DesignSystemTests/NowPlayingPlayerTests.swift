// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MediaKit
import Testing

@testable import DesignSystem

@Suite("Now Playing player")
struct NowPlayingPlayerTests {
  private let start = Date(timeIntervalSinceReferenceDate: 1000)

  private func media(position: TimeInterval?, duration: TimeInterval?, isPlaying: Bool) -> NowPlaying {
    NowPlaying(
      title: "Song", artist: "Artist", album: "", isPlaying: isPlaying, duration: duration, position: position,
      updatedAt: start, bundleID: "com.apple.Music")
  }

  @Test("the time moves on while it plays, stands still while paused, and stays within the track")
  func elapsed() {
    let later = start.addingTimeInterval(5)
    #expect(NowPlayingClock.elapsed(media(position: 10, duration: 100, isPlaying: true), at: later) == 15)
    #expect(NowPlayingClock.elapsed(media(position: 10, duration: 100, isPlaying: false), at: later) == 10)
    #expect(NowPlayingClock.elapsed(media(position: 98, duration: 100, isPlaying: true), at: later) == 100)
    #expect(NowPlayingClock.elapsed(media(position: nil, duration: 100, isPlaying: true), at: later) == nil)
    #expect(NowPlayingClock.elapsed(media(position: 10, duration: nil, isPlaying: true), at: later) == 15)
  }

  @Test("times read as minutes and seconds, with hours when there are any")
  func text() {
    #expect(NowPlayingClock.text(0) == "0:00")
    #expect(NowPlayingClock.text(187.9) == "3:07")
    #expect(NowPlayingClock.text(3725) == "1:02:05")
  }
}
