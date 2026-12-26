// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import Observation

/// The system's Now Playing for every module that shows it (DESIGN.md §2.1): one reader
/// for the whole app, started by the first subscriber and stopped with the last, so the
/// Island module and a Now Playing widget elsewhere share one adapter process, and with
/// nothing subscribed nothing runs. Backend 1 (mediaremote-adapter) when the app carries
/// it; if its process dies, backend 2 (Music's and Spotify's notifications) without
/// retrying.
@MainActor
@Observable
public final class MediaCenter {
  /// The app's reader. Created at the first use, not at launch.
  public static let shared = MediaCenter()

  /// What plays now; `nil` when nothing does or nothing subscribes.
  public private(set) var nowPlaying: NowPlaying?
  /// The last track heard, kept once nothing plays (DockFix's "Last Song") and after
  /// the last subscriber left, for this run of the app.
  public private(set) var lastPlayed: NowPlaying?
  /// Play/pause, next, previous and seeking are possible.
  public private(set) var canSendCommands = false

  @ObservationIgnored private var backend: (any MediaBackend)?
  /// Position of `backend` in the list: only the first (the adapter) can fail over.
  @ObservationIgnored private var backendIndex = 0
  @ObservationIgnored private var bag: ResourceBag?
  @ObservationIgnored private var subscribers: [UUID: @MainActor (NowPlaying?) -> Void] = [:]
  @ObservationIgnored private let makeBackends:
    @MainActor (_ onFailure: @escaping @MainActor () -> Void) -> [any MediaBackend]

  /// `makeBackends` gives the backends to try in order; the default is the adapter in the
  /// app bundle, then the notifications.
  init(makeBackends: @escaping @MainActor (_ onFailure: @escaping @MainActor () -> Void) -> [any MediaBackend]) {
    self.makeBackends = makeBackends
  }

  convenience init() {
    self.init { onFailure in
      var backends: [any MediaBackend] = []
      if let payload = AdapterMediaBackend.Payload.inMainBundle() {
        backends.append(AdapterMediaBackend(payload: payload, onFailure: onFailure))
      }
      backends.append(NotificationMediaBackend())
      return backends
    }
  }

  /// MediaRemote's command function resolves: the modules' health check.
  public nonisolated static var systemCommandsAvailable: Bool { MediaRemoteBridge.isAvailable }

  /// Number of subscribers, for tests and diagnostics.
  public var subscriberCount: Int { subscribers.count }

  /// Calls `onChange` at every change until the token is cancelled in `resources` (the
  /// module's bag, so turning the module off unsubscribes). The first subscriber starts
  /// the reader; one that arrives later gets what plays right away.
  @discardableResult
  public func subscribe(
    in resources: ResourceBag, onChange: @escaping @MainActor (NowPlaying?) -> Void
  ) -> ResourceBag.Token {
    let id = UUID()
    subscribers[id] = onChange
    if backend == nil {
      start()
    } else if let nowPlaying {
      onChange(nowPlaying)
    }
    return resources.add(.subscription) { [weak self] in self?.unsubscribe(id) }
  }

  @discardableResult
  public func send(_ command: MediaCommand) -> Bool { backend?.send(command) ?? false }

  /// Moves the track to `seconds` from its start.
  @discardableResult
  public func seek(to seconds: TimeInterval) -> Bool { backend?.seek(to: seconds) ?? false }

  private func unsubscribe(_ id: UUID) {
    guard subscribers.removeValue(forKey: id) != nil, subscribers.isEmpty else { return }
    stop()
  }

  private func start(skipping skipped: Int = 0) {
    guard let candidate = makeBackends({ [weak self] in self?.failed() }).dropFirst(skipped).first else { return }
    let bag = ResourceBag()
    self.bag = bag
    backend = candidate
    backendIndex = skipped
    // Lines still arriving from a backend that was replaced or stopped are dropped.
    candidate.start(in: bag) { [weak self, weak candidate] playing in
      guard let self, let candidate, self.backend === candidate else { return }
      self.changed(playing)
    }
    // A backend that failed while starting has already moved on through `failed()`.
    guard backend === candidate else { return }
    canSendCommands = candidate.canSendCommands
  }

  /// The adapter died: the notifications take over, and what it showed is no longer
  /// reliable, so the subscribers hear "nothing plays" (with the new backend's commands).
  private func failed() {
    guard backend != nil, backendIndex == 0 else { return }
    let old = bag
    backend = nil
    bag = nil
    old?.cancelAll()
    start(skipping: 1)
    changed(nil)
  }

  private func stop() {
    let old = bag
    backend = nil
    bag = nil
    old?.cancelAll()
    nowPlaying = nil
    canSendCommands = false
  }

  private func changed(_ playing: NowPlaying?) {
    nowPlaying = playing
    if let playing { lastPlayed = playing }
    canSendCommands = backend?.canSendCommands ?? false
    for handler in subscribers.values { handler(playing) }
  }
}
