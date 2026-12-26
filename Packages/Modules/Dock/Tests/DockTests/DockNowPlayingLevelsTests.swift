// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// Now Playing in the dock with sound levels in place of the progress, as the
/// maintainer's DockFix.
@Suite("Now Playing levels")
@MainActor
struct DockNowPlayingLevelsTests {
  @Test("the progress by default; the choice is kept and reaches the bar")
  func setting() throws {
    #expect(!DockSettings().nowPlayingLevels)
    var settings = DockSettings()
    settings.nowPlayingLevels = true
    #expect(try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings)).nowPlayingLevels)
    let content = DockBarView.Content(
      settings: settings, tiles: [], metrics: settings.metrics(), launching: [], trashIsFull: false)
    #expect(content.nowPlayingLevels)
    #expect(content.look == settings.look)
    #expect(content.edge == settings.edge)
  }

  @Test("DockFix's Now Playing brings its \"levels\", written as text")
  func imported() throws {
    let on = #"""
      {"items": [{"kind": "nowPlaying", "config": {"levels": "true", "progress": "false"}}]}
      """#
    #expect(try #require(DockFixImport.read(Data(on.utf8), over: DockSettings())).settings.nowPlayingLevels)
    var levels = DockSettings()
    levels.nowPlayingLevels = true
    let off = #"{"items": [{"kind": "nowPlaying", "config": {"levels": "false"}}]}"#
    #expect(try #require(DockFixImport.read(Data(off.utf8), over: levels)).settings.nowPlayingLevels == false)
    let none = #"{"items": [{"kind": "clock", "config": {}}]}"#
    #expect(try #require(DockFixImport.read(Data(none.utf8), over: levels)).settings.nowPlayingLevels)
  }

  @Test("album colours by default; DockFix's Glass style comes along and reaches the bar")
  func glass() throws {
    #expect(!DockSettings().nowPlayingGlass)
    let file = #"{"items": [], "behavior": {"nowPlayingStyle": "glass"}}"#
    let settings = try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings
    #expect(settings.nowPlayingGlass)
    let content = DockBarView.Content(
      settings: settings, tiles: [], metrics: settings.metrics(), launching: [], trashIsFull: false)
    #expect(content.nowPlayingGlass)
    let album = #"{"items": [], "behavior": {"nowPlayingStyle": "albumColors"}}"#
    #expect(try #require(DockFixImport.read(Data(album.utf8), over: settings)).settings.nowPlayingGlass == false)
  }
}
