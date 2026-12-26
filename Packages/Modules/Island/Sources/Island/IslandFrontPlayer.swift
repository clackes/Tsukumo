// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// NotchNook's "hide Now Playing while the playing app is in front": the player's own
/// window already shows the track, so the closed notch stays clear. The app in front is
/// followed through `NSWorkspace`'s activation notice, never polled.
extension IslandModel {
  /// The option is on and the app playing is the one in front.
  var musicHiddenInFront: Bool {
    guard hidesMusicInFront, let player = media?.bundleID, !player.isEmpty else { return false }
    return frontAppID == player
  }

  /// A new track shows beside the notch (or as a card) unless its player is in front.
  var announcesTracks: Bool { showTrackChanges && !musicHiddenInFront }
}

extension IslandModule {
  func observeFrontApp() {
    model?.frontAppID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    context.resources.addObserver(
      NSWorkspace.didActivateApplicationNotification, center: NSWorkspace.shared.notificationCenter
    ) { [weak self] in
      guard let self, let model = self.model else { return }
      let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
      guard front != model.frontAppID else { return }
      let wasHidden = model.musicHiddenInFront
      model.frontAppID = front
      if model.musicHiddenInFront != wasHidden { self.update() }
    }
  }

  func setHidesMusicInFront(_ value: Bool) {
    guard let model, model.hidesMusicInFront != value else { return }
    model.hidesMusicInFront = value
    try? context.settings.set(value, forKey: "hidesMusicInFront", moduleID: Self.descriptor.id)
    update()
  }
}
