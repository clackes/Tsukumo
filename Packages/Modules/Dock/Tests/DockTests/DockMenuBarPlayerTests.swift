// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import Foundation
import MediaKit
import SwiftUI
import Testing

@testable import Dock

/// DockFix's menu bar player: "Compact shows the cover. Full adds the song."
@Suite("Menu bar player")
@MainActor
struct DockMenuBarPlayerTests {
  private func media(_ title: String, artist: String = "Artist") -> NowPlaying {
    NowPlaying(
      title: title, artist: artist, album: "", isPlaying: true, duration: nil, position: nil,
      updatedAt: Date(timeIntervalSinceReferenceDate: 0), bundleID: "com.apple.Music")
  }

  @Test("a note before anything played; compact keeps the song for VoiceOver only")
  func compact() {
    let idle = DockMenuBarPlayer.content(nil, size: .full)
    #expect(idle.symbol == "music.note")
    #expect(idle.title == nil)
    let playing = DockMenuBarPlayer.content(media("Song"), size: .compact)
    #expect(playing.title == nil)
    #expect(playing.accessibilityLabel.contains("Song — Artist"))
  }

  @Test("full adds the song, cut with an ellipsis past its length")
  func full() {
    #expect(DockMenuBarPlayer.content(media("Song"), size: .full).title == "Song — Artist")
    #expect(DockMenuBarPlayer.content(media("Song", artist: ""), size: .full).title == "Song")
    let long = DockMenuBarPlayer.content(media(String(repeating: "a", count: 40)), size: .full).title ?? ""
    #expect(long.count == DockMenuBarPlayer.titleLimit)
    #expect(long.hasSuffix("…"))
    #expect(DockMenuBarPlayer.shortened("abc", limit: 3) == "abc")
    #expect(DockMenuBarPlayer.shortened("ab cd", limit: 4) == "ab…")
  }

  @Test("the cover as tall as the bar's icons")
  func thumbnail() {
    let image = NSImage(size: NSSize(width: 300, height: 300))
    #expect(DockMenuBarPlayer.thumbnail(image).size == NSSize(width: 18, height: 18))
  }

  @Test("off and compact in older saves, kept across profiles, brought from DockFix")
  func saved() throws {
    let old = try JSONDecoder().decode(DockSettings.self, from: Data("{}".utf8))
    #expect(old.menuBarPlayer == DockMenuBarPlayerSettings())
    var settings = DockSettings()
    settings.menuBarPlayer = DockMenuBarPlayerSettings(isOn: true, size: .full)
    let decoded = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(decoded.menuBarPlayer == settings.menuBarPlayer)
    #expect(DockProfiles.settings(loading: DockSettings(), over: settings).menuBarPlayer == settings.menuBarPlayer)
    let json = #"{"items": [], "behavior": {"menuBarPlayer": true, "menuBarPlayerSize": "full"}}"#
    let result = try #require(DockFixImport.read(Data(json.utf8), over: DockSettings()))
    #expect(result.settings.menuBarPlayer == DockMenuBarPlayerSettings(isOn: true, size: .full))
    let sizeOnly = #"{"items": [], "behavior": {"menuBarPlayerSize": "full"}}"#
    let kept = try #require(DockFixImport.read(Data(sizeOnly.utf8), over: DockSettings()))
    #expect(!kept.settings.menuBarPlayer.isOn)
  }

  @Test("a popover of the dock closes when the full-screen player opens")
  func popoverMakesWay() {
    let popover = DockPopover()
    popover.show(
      Color.clear.frame(width: 20, height: 20), key: "player", tileRect: CGRect(x: 100, y: 100, width: 10, height: 10),
      edge: .bottom)
    #expect(popover.isOpen)
    NotificationCenter.default.post(name: NowPlayingFullScreen.didOpen, object: nil)
    #expect(!popover.isOpen)
  }
}
