// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import ModuleKit
import SwiftUI

/// Island activities: the temporary ones (charging, new track, event, HUD,
/// unlock) and the rest state (lock, music playing).
extension IslandModule {
  /// Shows an activity for a few seconds; a single one-shot task, in the `ResourceBag`.
  /// Null `duration`: the activity stays until another replaces it (screen locked).
  func show(_ activity: IslandActivity, for duration: Duration? = IslandModule.activityDuration) {
    guard let model else { return }
    if let activityToken { context.resources.cancel(activityToken) }
    activityToken = nil
    model.activity = activity
    if let duration {
      let task = Task { [weak self] in
        try? await Task.sleep(for: duration, tolerance: .milliseconds(300))
        guard !Task.isCancelled else { return }
        self?.clearActivity()
      }
      activityToken = context.resources.addTask(task)
    }
    // After the token: a timed activity is how `update` tells a track change from playing music.
    update()
  }

  /// How long a card with buttons waits for a press.
  static let cardDuration: Duration = .seconds(15)

  /// A button on an alert's card: the press goes back to the sender on the bus, and the card goes.
  func respond(to alertID: UUID, with actionID: String) {
    // The Island's own card (a finished download) answers here, not on the bus.
    guard !revealDownload(alertID: alertID) else {
      clearActivity()
      return
    }
    let events = context.events
    let response = NotchAlertResponse(alertID: alertID, actionID: actionID)
    Task { await events.publish(response, on: .notchAlertResponses) }
    clearActivity()
  }

  /// Notices from other modules (a finished timer) on the shared bus: one suspended
  /// task, woken only when one arrives.
  func listenForAlerts() async {
    let (stream, subscription) = await context.events.subscribe(to: .notchAlerts)
    context.resources.addSubscription(subscription)
    let task = Task { [weak self] in
      for await alert in stream {
        self?.show(
          .alert(alert), for: alert.actions.isEmpty ? IslandModule.eventActivityDuration : IslandModule.cardDuration)
      }
    }
    context.resources.addTask(task)
  }

  func clearActivity() {
    if let activityToken { context.resources.cancel(activityToken) }
    activityToken = nil
    model?.activity = restingActivity
    update()
  }

  /// What the island shows when there is no temporary activity: the lock while
  /// the screen is locked, otherwise the music **while it plays** (artwork and waves)
  /// and for a while after it pauses, unless the lyrics scroll in its place; then the
  /// Shelf's files, when that is chosen.
  var restingActivity: IslandActivity? {
    model.flatMap { Self.restingActivity(of: $0, screenLocked: isScreenLocked) }
  }

  static func restingActivity(of model: IslandModel, screenLocked: Bool) -> IslandActivity? {
    if screenLocked, model.lockEnabled { return .lock(isLocked: true) }
    if model.downloadActivityEnabled, let download = model.download {
      return .download(download)
    }
    if let media = model.media, media.isPlaying || model.musicLingers, !model.showsLyrics,
      !model.musicHiddenInFront
    {
      return .track(title: media.title)
    }
    if model.shelfActivityEnabled, model.shelfEnabled, !model.shelf.isEmpty { return .shelf(count: model.shelf.count) }
    return nil
  }

  /// The music stays in the closed notch, its bars still, for `idleTimeout` seconds
  /// after it pauses (NotchNook's idle timeout, 10 s by default); none at zero. One
  /// task in the `ResourceBag`, cancelled when the music plays again.
  func startLinger() {
    stopLinger()
    guard let model, model.idleTimeout > 0 else { return }
    model.musicLingers = true
    let timeout = Duration.milliseconds(Int(model.idleTimeout * 1000))
    let task = Task { [weak self] in
      try? await Task.sleep(for: timeout, tolerance: .milliseconds(300))
      guard !Task.isCancelled, let self else { return }
      self.lingerToken = nil
      self.model?.musicLingers = false
      self.update()
    }
    lingerToken = context.resources.addTask(task)
  }

  func stopLinger() {
    if let lingerToken { context.resources.cancel(lingerToken) }
    lingerToken = nil
    model?.musicLingers = false
  }

  func setIdleTimeout(_ value: Double) {
    let value = IslandHoverDelays.clampedIdle(value)
    model?.idleTimeout = value
    try? context.settings.set(value, forKey: "idleTimeout", moduleID: Self.descriptor.id)
  }

  /// Realigns the rest state (music started, stopped, lyrics appeared).
  /// Does not touch a temporary activity in progress nor the lock.
  func alignRestingActivity() {
    guard let model, activityToken == nil else { return }
    switch model.activity {
    case nil, .track, .shelf, .download:
      let resting = restingActivity
      if model.activity != resting { model.activity = resting }
    default:
      return
    }
  }
}

/// Open panel: battery in the notch band, track and controls below.
