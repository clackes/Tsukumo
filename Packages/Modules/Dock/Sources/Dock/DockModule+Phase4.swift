// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

// MARK: Badges, minimised windows, live icons (phase 4)

extension DockModule {
  /// Reads Apple's hidden Dock for badges and minimised windows, on its events only,
  /// and keeps Calendar's and Clock's icons right after a wake or a clock change.
  func startSystemDockItems() {
    systemDockItems.onChange = { [weak self] in
      self?.refresh()
      self?.bounceGrownBadges()
      self?.completeSystemDockHideWhenIdle()
    }
    systemDockItems.pollsBadges = preferences.showsBadges
    systemDockItems.tracksMinimizedApps = preferences.marksMinimizedApps
    systemDockItems.start(resources: context.resources)
    let resources = context.resources
    let workspace = NSWorkspace.shared.notificationCenter
    resources.addObserver(NSWorkspace.didWakeNotification, center: workspace) { [weak self] in
      self?.bar?.refreshLiveIcons()
    }
    for name in [Notification.Name.NSSystemClockDidChange, .NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
      resources.addObserver(name) { [weak self] in self?.bar?.refreshLiveIcons() }
    }
  }

  /// An app's icon jumps once when its badge grows (`BadgeWatch` decides which).
  private func bounceGrownBadges() {
    let grown = badgeWatch.read(shownBadges)
    guard preferences.badgeBounces, !grown.isEmpty else { return }
    bar?.bounceOnce(grown)
  }

  /// The running apps, those with every window minimised marked so while the dock
  /// marks them (DockFix's "distinguish minimized").
  var runningAppsForTiles: [RunningApp] {
    guard preferences.marksMinimizedApps else { return running.apps }
    let minimized = systemDockItems.minimizedApps
    return running.apps.map { app in
      var app = app
      app.isMinimized = minimized.contains(app.bundleID)
      return app
    }
  }

  /// Apple's badges as the dock shows them: none while badges are off, none for apps
  /// set to Off.
  var shownBadges: [String: String] {
    preferences.showsBadges
      ? DockBadgeLook.shown(systemDockItems.badges, overrides: preferences.badgeOverrides) : [:]
  }

  /// "Badge" in an app's menu, while badges show: as in Settings, or its own.
  func addBadgeMenu(bundleID: String, to menu: NSMenu) {
    guard preferences.showsBadges else { return }
    let current = preferences.badgeOverrides[bundleID]
    let submenu = NSMenu()
    let choices: [(String, DockBadgeOverride?)] = [
      ("As in Settings", nil), ("Count", .count), ("Dot", .dot), ("Off", .off),
    ]
    for (title, choice) in choices {
      let item = DockMenuItem(title) { [weak self] in self?.setBadge(choice, bundleID: bundleID) }
      item.state = choice == current ? .on : .off
      submenu.addItem(item)
    }
    let item = NSMenuItem(title: "Badge", action: nil, keyEquivalent: "")
    item.submenu = submenu
    menu.addItem(item)
  }

  private func setBadge(_ choice: DockBadgeOverride?, bundleID: String) {
    var new = preferences
    new.badgeOverrides[bundleID] = choice
    apply(new)
  }

  /// A minimised window's menu: its title and a way back.
  func windowMenu(id: String, title: String) -> NSMenu {
    let menu = NSMenu()
    let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    header.isEnabled = false
    menu.addItem(header)
    menu.addItem(.separator())
    menu.addItem(DockMenuItem("Restore") { [weak self] in self?.systemDockItems.restore(id) })
    return menu
  }
}
