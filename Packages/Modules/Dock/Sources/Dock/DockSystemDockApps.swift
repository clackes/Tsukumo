// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DockSystem

/// DockFix's "Apps from Apple's Dock": the apps kept in Apple's Dock that this dock
/// lacks join it, after the apps already kept and in Apple's order. Nothing in the dock
/// moves, unlike "Use the apps of Apple's Dock again", which starts over.
extension DockItems {
  /// The apps of `pinned` the dock does not have: not kept, not in an app folder, and
  /// not hidden with "Never Show in Dock". Each once, in order.
  static func missing(_ pinned: [String], in items: [DockItem], hidden: [String]) -> [String] {
    var present = Set(hidden)
    for item in items {
      switch item {
      case .app(let bundleID): present.insert(bundleID)
      case .appFolder(_, _, let apps): present.formUnion(apps)
      default: break
      }
    }
    return pinned.filter { present.insert($0).inserted }
  }

  /// `apps` kept right after the last kept app (at the start when there is none).
  static func adding(_ apps: [String], to items: [DockItem]) -> [DockItem] {
    let last = items.lastIndex { item in
      if case .app = item { return true }
      return false
    }
    var items = items
    items.insert(contentsOf: apps.map(DockItem.app), at: last.map { $0 + 1 } ?? 0)
    return items
  }
}

extension DockModule {
  /// The apps "Add Apps from Apple's Dock" would add now.
  func missingSystemDockApps() -> [String] {
    DockItems.missing(
      DockItems.pinnedBundleIDs(from: SystemDockPreferences()), in: items, hidden: preferences.hiddenApps)
  }

  /// Settings' button: says which apps would join and adds them once confirmed, or
  /// that there is nothing to add.
  func offerSystemDockApps() {
    let apps = missingSystemDockApps()
    let alert = NSAlert()
    guard !apps.isEmpty else {
      alert.messageText = String(localized: "Nothing to Add")
      alert.informativeText = String(localized: "Every app in Apple's Dock is already in yours.")
      alert.runModal()
      return
    }
    alert.messageText =
      apps.count == 1
      ? String(localized: "Add 1 App from Apple's Dock?")
      : String(localized: "Add \(apps.count) Apps from Apple's Dock?")
    let names = apps.map(appName).formatted(.list(type: .and))
    alert.informativeText = String(localized: "\(names) will go after the apps already in your dock.")
    alert.addButton(withTitle: String(localized: "Add"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    addSystemDockApps(apps)
  }
}
