// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import Testing

@testable import MediaKit

/// A backend that records what the center does with it.
@MainActor
private final class FakeBackend: MediaBackend {
  var onChange: (@MainActor @Sendable (NowPlaying?) -> Void)?
  var started = 0
  var stopped = 0
  var sent: [MediaCommand] = []
  var failsOnStart = false
  var failure: (@MainActor () -> Void)?
  let commands: Bool

  init(commands: Bool) { self.commands = commands }

  func start(in resources: ResourceBag, onChange: @escaping @MainActor @Sendable (NowPlaying?) -> Void) {
    started += 1
    self.onChange = onChange
    resources.add(.process) { [weak self] in self?.stopped += 1 }
    if failsOnStart { failure?() }
  }

  func send(_ command: MediaCommand) -> Bool {
    sent.append(command)
    return commands
  }

  func seek(to seconds: TimeInterval) -> Bool { commands }
  var canSendCommands: Bool { commands }
}

@Suite("Media: the shared reader")
@MainActor
struct MediaCenterTests {
  private let track = NowPlaying(
    title: "Song", artist: "Artist", album: "", isPlaying: true, duration: 200, position: 10,
    updatedAt: Date(timeIntervalSince1970: 0), bundleID: "com.apple.Music")

  @Test("the first subscriber starts the reader, the last one stops it; a late one hears what plays")
  func sharing() {
    let adapter = FakeBackend(commands: true)
    let center = MediaCenter { failure in
      adapter.failure = failure
      return [adapter]
    }
    let island = ResourceBag()
    let widget = ResourceBag()
    var heardByIsland: [NowPlaying?] = []
    var heardByWidget: [NowPlaying?] = []
    center.subscribe(in: island) { heardByIsland.append($0) }
    #expect(adapter.started == 1)
    #expect(center.canSendCommands)
    adapter.onChange?(track)
    center.subscribe(in: widget) { heardByWidget.append($0) }
    #expect(adapter.started == 1)
    #expect(heardByWidget == [track])
    #expect(center.send(.next))
    #expect(adapter.sent == [.next])
    island.cancelAll()
    #expect(adapter.stopped == 0)
    #expect(center.subscriberCount == 1)
    widget.cancelAll()
    #expect(adapter.stopped == 1)
    #expect(center.nowPlaying == nil)
    #expect(!center.canSendCommands)
    #expect(heardByIsland == [track])
  }

  @Test("the last track stays known once nothing plays, also after the last subscriber left")
  func lastPlayed() {
    let adapter = FakeBackend(commands: true)
    let center = MediaCenter { _ in [adapter] }
    let bag = ResourceBag()
    center.subscribe(in: bag) { _ in }
    #expect(center.lastPlayed == nil)
    adapter.onChange?(track)
    adapter.onChange?(nil)
    #expect(center.nowPlaying == nil)
    #expect(center.lastPlayed == track)
    bag.cancelAll()
    #expect(center.lastPlayed == track)
    let last = track.asLastPlayed
    #expect(!last.isPlaying)
    #expect(last.position == nil)
    #expect(last.progressInterval == nil)
    #expect(last.title == track.title)
  }

  @Test("when the adapter dies the notifications take over and everyone hears nothing plays")
  func fallback() {
    let adapter = FakeBackend(commands: true)
    let notifications = FakeBackend(commands: false)
    let center = MediaCenter { failure in
      adapter.failure = failure
      return [adapter, notifications]
    }
    let bag = ResourceBag()
    var heard: [NowPlaying?] = []
    center.subscribe(in: bag) { heard.append($0) }
    adapter.onChange?(track)
    adapter.failure?()
    #expect(adapter.stopped == 1)
    #expect(notifications.started == 1)
    #expect(heard == [track, nil])
    #expect(!center.canSendCommands)
    // A second failure report from the dead adapter changes nothing.
    adapter.failure?()
    #expect(notifications.started == 1)
  }

  @Test("an adapter that fails while starting leaves the notifications in charge")
  func failsAtStart() {
    let adapter = FakeBackend(commands: true)
    adapter.failsOnStart = true
    let notifications = FakeBackend(commands: false)
    let center = MediaCenter { failure in
      adapter.failure = failure
      return [adapter, notifications]
    }
    center.subscribe(in: ResourceBag()) { _ in }
    #expect(notifications.started == 1)
    #expect(!center.canSendCommands)
  }
}
