// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ApplicationServices

/// One read of Apple's Dock and of the apps' minimised windows, away from the main thread.
/// Unchecked: Accessibility elements are immutable references that any thread may use.
struct SystemDockScan: @unchecked Sendable {
  struct OwnedWindow {
    let title: String
    let bundleID: String
    let pid: pid_t
    let window: DockWindows.Window
  }

  /// What the last read found, to ask the apps for their windows only when needed.
  struct Request: @unchecked Sendable {
    let list: AXUIElement
    let titles: [String]
    let lacksOwners: Bool
    let minimized: [MinimizedWindow]
    let tracksMinimizedApps: Bool
    let timeout: Float
  }

  struct BadgeItems: @unchecked Sendable {
    let items: [(element: AXUIElement, bundleID: String)]
  }

  var badges: [String: String] = [:]
  var badgeItems: [(element: AXUIElement, bundleID: String)] = []
  var windowTitles: [String] = []
  var windowItems: [AXUIElement] = []
  var minimized: [MinimizedWindow] = []
  var minimizedApps: Set<String> = []
  /// The apps' minimised windows, when they were read again.
  var owned: [OwnedWindow]? = []

  @concurrent
  static func read(_ request: Request) async -> SystemDockScan {
    var scan = SystemDockScan()
    let entries = entries(of: request.list)
    var byName: [String: String] = [:]
    for app in NSWorkspace.shared.runningApplications {
      guard let name = app.localizedName, let bundleID = app.bundleIdentifier, byName[name] == nil else { continue }
      byName[name] = bundleID
    }
    let bundleIDAt: (URL) -> String? = { Bundle(url: $0)?.bundleIdentifier }
    scan.badges = SystemDockItems.badges(entries.map(\.entry), bundleIDAt: bundleIDAt, bundleIDByName: byName)
    scan.badgeItems = entries.compactMap { item in
      guard item.entry.kind == .app,
        let bundleID = SystemDockItems.bundleID(of: item.entry, bundleIDAt: bundleIDAt, bundleIDByName: byName)
      else { return nil }
      AXUIElementSetMessagingTimeout(item.element, request.timeout)
      return (item.element, bundleID)
    }
    let windows = entries.filter { $0.entry.kind == .minimizedWindow }
    scan.windowTitles = windows.map(\.entry.title)
    scan.windowItems = windows.map(\.element)
    // A window caught in its minimise animation is not minimised yet for its app:
    // one left without an app is looked up again at the next full read.
    if scan.windowTitles != request.titles || request.lacksOwners {
      let owned = windows.isEmpty ? [] : minimizedWindowsOfApps()
      scan.minimized = SystemDockItems.minimized(
        windows.map(\.entry), owners: Dictionary(grouping: owned, by: \.title).mapValues { $0.map(\.bundleID) })
      scan.owned = owned
    } else {
      scan.minimized = request.minimized
      scan.owned = nil
    }
    scan.minimizedApps = request.tracksMinimizedApps ? appsAllMinimized(scan.minimized) : []
    return scan
  }

  /// The badges of these items; nil when one of them is gone.
  @concurrent
  static func labels(of items: BadgeItems) async -> [String: String]? {
    var labels: [String: String] = [:]
    for item in items.items {
      var value: CFTypeRef?
      let result = AXUIElementCopyAttributeValue(item.element, "AXStatusLabel" as CFString, &value)
      if result == .invalidUIElement || result == .cannotComplete { return nil }
      if let label = SystemDockItems.label(value as? String) { labels[item.bundleID] = label }
    }
    return labels
  }

  private static func entries(of list: AXUIElement) -> [(entry: SystemDockEntry, element: AXUIElement)] {
    guard let items: [AXUIElement] = attribute(list, kAXChildrenAttribute) else { return [] }
    return items.map { item in
      let entry = SystemDockEntry(
        kind: SystemDockItems.kind(subrole: attribute(item, kAXSubroleAttribute)),
        title: attribute(item, kAXTitleAttribute) ?? "",
        url: attribute(item, kAXURLAttribute),
        statusLabel: attribute(item, "AXStatusLabel"))
      return (entry, item)
    }
  }

  /// The apps with every window minimised, among those owning the Dock's minimised
  /// windows: one Accessibility read of each one's windows.
  private static func appsAllMinimized(_ windows: [MinimizedWindow]) -> Set<String> {
    SystemDockItems.allMinimized(windows) { bundleID in
      guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
        return true
      }
      return DockWindows.hasOpenWindow(app.processIdentifier)
    }
  }

  /// Every regular app's minimised windows, read only when the Dock lists some.
  private static func minimizedWindowsOfApps() -> [OwnedWindow] {
    let me = ProcessInfo.processInfo.processIdentifier
    return NSWorkspace.shared.runningApplications.flatMap { app -> [OwnedWindow] in
      guard app.activationPolicy == .regular, app.processIdentifier != me, let bundleID = app.bundleIdentifier
      else { return [] }
      return DockWindows.minimizedWindows(of: app.processIdentifier).map { window in
        OwnedWindow(title: window.title, bundleID: bundleID, pid: app.processIdentifier, window: window)
      }
    }
  }

  static func attribute<Value>(_ element: AXUIElement, _ name: String) -> Value? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value as? Value
  }
}
