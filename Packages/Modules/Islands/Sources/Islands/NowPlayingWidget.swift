// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import MediaKit
import ModuleKit
import Observation
import SwiftUI

/// Now Playing without the Island module (DESIGN.md §2.1.8). It listens to the app's
/// shared reader (`MediaCenter`) only while one of its widgets is on screen, so the
/// reader's perl process runs only then (or while the Island module is on), and decodes
/// each cover once.
@MainActor
@Observable
final class NowPlayingFeed {
  private(set) var artwork: NSImage?
  @ObservationIgnored private var artworkData: Data?
  @ObservationIgnored private var bag: ResourceBag?
  @ObservationIgnored private var viewers = 0

  func widgetAppeared() {
    viewers += 1
    guard viewers == 1 else { return }
    let bag = ResourceBag()
    self.bag = bag
    let center = MediaCenter.shared
    center.subscribe(in: bag) { [weak self] playing in self?.decode((playing ?? center.lastPlayed)?.artwork) }
    decode((center.nowPlaying ?? center.lastPlayed)?.artwork)
  }

  func widgetDisappeared() {
    viewers = max(0, viewers - 1)
    guard viewers == 0 else { return }
    stop()
  }

  /// The module stops: no widget listens any more.
  func stop() {
    bag?.cancelAll()
    bag = nil
    viewers = 0
    decode(nil)
  }

  private func decode(_ data: Data?) {
    guard data != artworkData else { return }
    artworkData = data
    artwork = data.flatMap(NSImage.init(data:))
  }
}

/// The Islands module's copy of Now Playing: the same tile as the Island module's.
struct NowPlayingWidget: View {
  let size: WidgetSize
  let feed: NowPlayingFeed

  var body: some View {
    let center = MediaCenter.shared
    NowPlayingTile(
      media: center.nowPlaying, artwork: feed.artwork, canSendCommands: center.canSendCommands, size: size,
      lastPlayed: center.lastPlayed
    ) { center.send($0) }
    .onAppear { feed.widgetAppeared() }
    .onDisappear { feed.widgetDisappeared() }
  }
}
