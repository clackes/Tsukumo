// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import MediaKit
import ModuleKit
import SwiftUI

/// DockFix's menu bar player sizes: "Compact shows the cover. Full adds the song."
enum DockMenuBarPlayerSize: String, Codable, CaseIterable, Sendable {
  case compact, full
}

/// DockFix's menu bar player as chosen: off by default, compact.
struct DockMenuBarPlayerSettings: Codable, Equatable, Sendable {
  var isOn = false
  var size = DockMenuBarPlayerSize.compact

  init(isOn: Bool = false, size: DockMenuBarPlayerSize = .compact) {
    self.isOn = isOn
    self.size = size
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    isOn = (try? container.decodeIfPresent(Bool.self, forKey: .isOn)) ?? false
    size = (try? container.decodeIfPresent(DockMenuBarPlayerSize.self, forKey: .size)) ?? .compact
  }
}

/// What the menu bar item shows. Pure, so it is tested.
enum DockMenuBarPlayer {
  static let autosaveName = "tsukumo.dock.player"
  /// The song's length in the bar, past which it ends in "…".
  static let titleLimit = 32

  /// A note (the cover in its place, when there is one), and with Full the song.
  static func content(_ media: NowPlaying?, size: DockMenuBarPlayerSize) -> StatusItemContent {
    guard let media else {
      return StatusItemContent(symbol: "music.note", accessibilityLabel: String(localized: "Nothing Playing"))
    }
    let song = media.artist.isEmpty ? media.title : "\(media.title) — \(media.artist)"
    return StatusItemContent(
      symbol: "music.note", title: size == .full ? shortened(song) : nil,
      accessibilityLabel: String(localized: "Now Playing: \(song)"))
  }

  static func shortened(_ text: String, limit: Int = titleLimit) -> String {
    guard text.count > limit else { return text }
    return String(text.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
  }

  /// The cover, small and rounded, as the bar's other icons are tall.
  static func thumbnail(_ image: NSImage, side: CGFloat = 18) -> NSImage {
    NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
      NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).addClip()
      image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
      return true
    }
  }
}

/// The song in the menu bar while it is chosen; a click opens the player under it. It
/// keeps the app's shared reader running meanwhile, as an open player does.
@MainActor
final class DockMenuBarPlayerItem {
  private let bag = ResourceBag()
  private let surface: StatusItemSurface
  private var popover: StatusPopover?
  private var size: DockMenuBarPlayerSize
  private var musicApp: MusicApp
  private var artwork: Data?
  private var cover: NSImage?

  init(surfaces: SurfaceManager, moduleID: String, size: DockMenuBarPlayerSize, musicApp: MusicApp) {
    self.size = size
    self.musicApp = musicApp
    surface = surfaces.makeStatusItem(
      autosaveName: DockMenuBarPlayer.autosaveName, content: DockMenuBarPlayer.content(nil, size: size),
      moduleID: moduleID, in: bag)
    if let button = surface.item?.button {
      let popover = StatusPopover(button: button) { [weak self] in
        AnyView(DockMenuBarPlayerPanel().environment(\.preferredMusicApp, self?.musicApp ?? .automatic))
      }
      self.popover = popover
      bag.add(.window) { popover.invalidate() }
    }
    MediaCenter.shared.subscribe(in: bag) { [weak self] _ in self?.refresh() }
    refresh()
  }

  func configure(size: DockMenuBarPlayerSize, musicApp: MusicApp) {
    self.size = size
    self.musicApp = musicApp
    refresh()
  }

  func invalidate() {
    bag.cancelAll()
    popover = nil
  }

  private func refresh() {
    let center = MediaCenter.shared
    let media = center.nowPlaying ?? center.lastPlayed?.asLastPlayed
    surface.updateIfChanged(DockMenuBarPlayer.content(media, size: size))
    if media?.artwork != artwork {
      artwork = media?.artwork
      cover = artwork.flatMap(NSImage.init(data:)).map { DockMenuBarPlayer.thumbnail($0) }
    }
    // A redraw puts the note back: the cover goes on top of it again.
    if let cover, let button = surface.item?.button, button.image !== cover { button.image = cover }
  }
}

/// The player under the menu bar item: the one opened from Now Playing in the dock.
struct DockMenuBarPlayerPanel: View {
  var body: some View {
    NowPlayingPlayer()
      .frame(height: DockWidgetDetail.size.height)
      .background(.black, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
      .environment(\.colorScheme, .dark)
  }
}
