// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

/// The app Now Playing opens while nothing plays, DockFix's "preferred music app":
/// Automatic is the app that played last (Music before anything has), or one chosen.
/// The raw values are DockFix's. Pure, so it is tested.
public enum MusicApp: String, CaseIterable, Codable, Sendable {
  case automatic, music, spotify

  public static let musicID = "com.apple.Music"
  public static let spotifyID = "com.spotify.client"

  /// The app to open; a chosen app that is not installed counts as Automatic.
  public func bundleID(lastPlayed: String?, isInstalled: (String) -> Bool) -> String {
    switch self {
    case .music: return Self.musicID
    case .spotify where isInstalled(Self.spotifyID): return Self.spotifyID
    case .automatic, .spotify:
      guard let lastPlayed, !lastPlayed.isEmpty else { return Self.musicID }
      return lastPlayed
    }
  }
}
