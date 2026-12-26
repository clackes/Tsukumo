// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// System Settings' panes in its tile's menu, as Apple's Dock and DockFix list them:
/// each opens System Settings on that pane through its `x-apple.systempreferences`
/// address (every pane here accepts it). Grouped as the sidebar of macOS 26.
enum DockSettingsPanes {
  static let bundleID = "com.apple.systempreferences"

  struct Pane: Equatable, Sendable {
    let title: String
    let id: String

    var url: URL? { URL(string: "x-apple.systempreferences:" + id) }
  }

  static let groups: [[Pane]] = [
    [
      Pane(title: "Wi-Fi", id: "com.apple.wifi-settings-extension"),
      Pane(title: "Bluetooth", id: "com.apple.BluetoothSettings"),
      Pane(title: "Network", id: "com.apple.Network-Settings.extension"),
      Pane(title: "Battery", id: "com.apple.Battery-Settings.extension"),
    ],
    [
      Pane(title: "General", id: "com.apple.systempreferences.GeneralSettings"),
      Pane(title: "Accessibility", id: "com.apple.Accessibility-Settings.extension"),
      Pane(title: "Appearance", id: "com.apple.Appearance-Settings.extension"),
      Pane(title: "Apple Intelligence & Siri", id: "com.apple.Siri-Settings.extension"),
      Pane(title: "Control Center", id: "com.apple.ControlCenter-Settings.extension"),
      Pane(title: "Desktop & Dock", id: "com.apple.Desktop-Settings.extension"),
      Pane(title: "Displays", id: "com.apple.Displays-Settings.extension"),
      Pane(title: "Spotlight", id: "com.apple.Spotlight-Settings.extension"),
      Pane(title: "Wallpaper", id: "com.apple.Wallpaper-Settings.extension"),
    ],
    [
      Pane(title: "Notifications", id: "com.apple.Notifications-Settings.extension"),
      Pane(title: "Sound", id: "com.apple.Sound-Settings.extension"),
      Pane(title: "Focus", id: "com.apple.Focus-Settings.extension"),
      Pane(title: "Screen Time", id: "com.apple.Screen-Time-Settings.extension"),
    ],
    [
      Pane(title: "Lock Screen", id: "com.apple.Lock-Screen-Settings.extension"),
      Pane(title: "Privacy & Security", id: "com.apple.settings.PrivacySecurity.extension"),
      Pane(title: "Touch ID & Password", id: "com.apple.Touch-ID-Settings.extension"),
      Pane(title: "Users & Groups", id: "com.apple.Users-Groups-Settings.extension"),
    ],
    [
      Pane(title: "Internet Accounts", id: "com.apple.Internet-Accounts-Settings.extension"),
      Pane(title: "Game Center", id: "com.apple.Game-Center-Settings.extension"),
      Pane(title: "Wallet & Apple Pay", id: "com.apple.WalletSettingsExtension"),
    ],
    [
      Pane(title: "Keyboard", id: "com.apple.Keyboard-Settings.extension"),
      Pane(title: "Mouse", id: "com.apple.Mouse-Settings.extension"),
      Pane(title: "Trackpad", id: "com.apple.Trackpad-Settings.extension"),
      Pane(title: "Printers & Scanners", id: "com.apple.Print-Scan-Settings.extension"),
    ],
  ]
}

extension DockModule {
  /// System Settings' tile lists its panes first, a group between separators each.
  func addSettingsPanes(of bundleID: String, to menu: NSMenu) {
    guard bundleID == DockSettingsPanes.bundleID else { return }
    let panes = NSMenu()
    for (index, group) in DockSettingsPanes.groups.enumerated() {
      if index > 0 { panes.addItem(.separator()) }
      for pane in group {
        guard let url = pane.url else { continue }
        panes.addItem(DockMenuItem(pane.title) { NSWorkspace.shared.open(url) })
      }
    }
    let parent = NSMenuItem(title: String(localized: "Settings"), action: nil, keyEquivalent: "")
    parent.submenu = panes
    menu.addItem(parent)
    menu.addItem(.separator())
  }
}
