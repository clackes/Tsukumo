// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import MediaKit

@Suite("Media: Music and Spotify notifications")
struct MediaNotificationTests {
  @Test("Spotify notification: duration in milliseconds, position in seconds")
  func spotify() throws {
    let now = Date(timeIntervalSince1970: 1000)
    let info: [AnyHashable: Any] = [
      "Player State": "Playing", "Name": "Track", "Artist": "Artist", "Album": "Disk",
      "Duration": 200_000, "Playback Position": 50.0,
    ]
    let playing = try #require(MediaNotificationParser.parse(source: .spotify, userInfo: info, now: now))
    #expect(playing.title == "Track" && playing.artist == "Artist" && playing.isPlaying)
    #expect(playing.duration == 200 && playing.position == 50)
    let interval = try #require(playing.progressInterval)
    #expect(interval.lowerBound == now.addingTimeInterval(-50))
    #expect(interval.upperBound == now.addingTimeInterval(150))
  }

  @Test("Music notification: no progress when paused; no track when stopped")
  func music() throws {
    let now = Date(timeIntervalSince1970: 0)
    let paused: [AnyHashable: Any] = ["Player State": "Paused", "Name": "Track", "Total Time": 180_000]
    let playing = try #require(MediaNotificationParser.parse(source: .music, userInfo: paused, now: now))
    #expect(!playing.isPlaying && playing.duration == 180 && playing.progressInterval == nil)
    #expect(MediaNotificationParser.parse(source: .music, userInfo: ["Player State": "Stopped"], now: now) == nil)
    #expect(MediaNotificationParser.parse(source: .music, userInfo: nil, now: now) == nil)
  }
}
