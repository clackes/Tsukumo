// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MediaKit
import ModuleKit
import Testing

@testable import Island

/// NotchNook's tray live activity: the Shelf's files beside the closed notch, at rest.
@Suite("Shelf in the closed notch")
@MainActor
struct IslandShelfActivityTests {
  private func model(files: Int) -> IslandModel {
    let model = IslandModel()
    model.shelf = (0..<files).map { _ in
      ShelfItem(url: URL(fileURLWithPath: "/tmp/file.txt"))
    }
    return model
  }

  @Test("off by default: the notch stays closed")
  func off() {
    #expect(!IslandModel().shelfActivityEnabled)
    #expect(IslandModule.restingActivity(of: model(files: 2), screenLocked: false) == nil)
  }

  @Test("on, the files show while nothing else is there; the lock and music come first")
  func on() {
    let model = model(files: 2)
    model.shelfActivityEnabled = true
    #expect(IslandModule.restingActivity(of: model, screenLocked: false) == .shelf(count: 2))
    #expect(IslandModule.restingActivity(of: model, screenLocked: true) == .lock(isLocked: true))
    model.media = NowPlaying(
      title: "Song", artist: "Artist", album: "", isPlaying: true, duration: 100, position: 1, updatedAt: Date(),
      bundleID: "com.apple.Music")
    #expect(IslandModule.restingActivity(of: model, screenLocked: false) == .track(title: "Song"))
    model.media = nil
    model.shelfEnabled = false
    #expect(IslandModule.restingActivity(of: model, screenLocked: false) == nil)
    let empty = self.model(files: 0)
    empty.shelfActivityEnabled = true
    #expect(IslandModule.restingActivity(of: empty, screenLocked: false) == nil)
  }

  @Test("it rests in the compact notch")
  func presentation() {
    #expect(IslandGeometry.presentation(isOpen: false, activity: .shelf(count: 1), hasNotch: true) == .compact)
  }
}
