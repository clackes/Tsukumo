// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem

// MARK: Floating and menu bar players (24 Dec 2026)

extension DockModule {
  /// Where the floating player was left, kept apart from the settings.
  static let floatingOriginKey = "floatingPlayerOrigin"
  /// The Island module's Now Playing widget, whose menu opens the floating player.
  static let nowPlayingWidgetID = "island.media"

  func startFloatingPlayer() {
    floatingPlayer.onMove = { [weak self] origin in
      guard let self else { return }
      try? self.context.settings.set(origin, forKey: Self.floatingOriginKey, moduleID: self.context.moduleID)
    }
    floatingPlayer.onClose = { [weak self] in self?.setFloatingPlayer(open: false) }
    updateFloatingPlayer()
  }

  /// Adds, removes or updates the menu bar player as the settings say.
  func updateMenuBarPlayer() {
    let wanted = preferences.menuBarPlayer
    guard wanted.isOn else {
      menuBarPlayer?.invalidate()
      menuBarPlayer = nil
      return
    }
    if let menuBarPlayer {
      menuBarPlayer.configure(size: wanted.size, musicApp: preferences.musicApp)
    } else {
      menuBarPlayer = DockMenuBarPlayerItem(
        surfaces: context.surfaces, moduleID: context.moduleID, size: wanted.size, musicApp: preferences.musicApp)
    }
  }

  /// Opens, closes or reshapes the floating player, and the menu bar player, as the
  /// settings say.
  func updateFloatingPlayer() {
    updateMenuBarPlayer()
    let wanted = preferences.floatingPlayer
    guard wanted.isOpen else {
      floatingPlayer.close()
      return
    }
    let saved = context.settings.value(forKey: Self.floatingOriginKey, moduleID: context.moduleID, as: CGPoint.self)
    floatingPlayer.show(layout: wanted.layout, musicApp: preferences.musicApp, saved: saved)
  }

  func setFloatingPlayer(open: Bool) {
    var new = preferences
    new.floatingPlayer.isOpen = open
    apply(new)
  }

  /// "Show Floating Player" or "Hide Floating Player", in Now Playing's menu.
  func addFloatingPlayerItem(to menu: NSMenu) {
    let open = preferences.floatingPlayer.isOpen
    let title = open ? "Hide Floating Player" : "Show Floating Player"
    menu.addItem(DockMenuItem(title) { [weak self] in self?.setFloatingPlayer(open: !open) })
    menu.addItem(.separator())
  }
}
