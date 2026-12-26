// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ApplicationServices

/// What a window preview's buttons do; the raw values are DockFix's names.
enum DockWindowAction: String, CaseIterable, Codable, Sendable {
  case close, minimize, fullScreen
}

/// An app's windows through Accessibility, for the tile's menu and the minimise click
/// action (DESIGN.md §2.2.3, phase 3). Without the Accessibility permission the list
/// is empty and the menus simply leave it out; nothing asks for it from here.
@MainActor
enum DockWindows {
  struct Window {
    let element: AXUIElement
    let title: String
    let isMinimized: Bool
  }

  /// Standard windows with a title, in the app's order (front first).
  nonisolated static func windows(of pid: pid_t) -> [Window] {
    guard AXIsProcessTrusted() else { return [] }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.25)
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
      let list = value as? [AXUIElement]
    else { return [] }
    return list.compactMap { element in
      guard string(element, kAXSubroleAttribute) == kAXStandardWindowSubrole as String,
        let title = string(element, kAXTitleAttribute), !title.isEmpty
      else { return nil }
      var minimized: CFTypeRef?
      AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &minimized)
      return Window(element: element, title: title, isMinimized: (minimized as? Bool) ?? false)
    }
  }

  /// Whether the app has a standard window that is not minimised, titled or not. When
  /// Accessibility cannot tell, it answers yes, so no app is marked minimised wrongly.
  nonisolated static func hasOpenWindow(_ pid: pid_t) -> Bool {
    guard AXIsProcessTrusted() else { return true }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.25)
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
      let list = value as? [AXUIElement]
    else { return true }
    return list.contains { element in
      guard string(element, kAXSubroleAttribute) == kAXStandardWindowSubrole as String else { return false }
      var minimized: CFTypeRef?
      AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &minimized)
      return (minimized as? Bool) != true
    }
  }

  /// The app's minimised windows of any kind (Calculator's is a dialog), for the dock's
  /// minimised-window tiles (phase 4).
  nonisolated static func minimizedWindows(of pid: pid_t) -> [Window] {
    guard AXIsProcessTrusted() else { return [] }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.25)
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
      let list = value as? [AXUIElement]
    else { return [] }
    return list.compactMap { element in
      var minimized: CFTypeRef?
      AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &minimized)
      guard (minimized as? Bool) == true else { return nil }
      return Window(element: element, title: string(element, kAXTitleAttribute) ?? "", isMinimized: true)
    }
  }

  /// Brings one window forward, out of the Dock if it was minimised.
  static func raise(_ window: Window, pid: pid_t) {
    if window.isMinimized {
      AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
    }
    AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
    NSRunningApplication(processIdentifier: pid)?.activate()
  }

  /// Minimises every window of the app. Returns false without the permission.
  @discardableResult
  static func minimizeAll(pid: pid_t) -> Bool {
    guard AXIsProcessTrusted() else { return false }
    for window in windows(of: pid) where !window.isMinimized {
      AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }
    return true
  }

  /// A window preview's buttons (phase 5): what the window's own title-bar buttons do.
  static func perform(_ action: DockWindowAction, on element: AXUIElement) {
    guard AXIsProcessTrusted() else { return }
    switch action {
    case .close:
      var value: CFTypeRef?
      guard AXUIElementCopyAttributeValue(element, kAXCloseButtonAttribute as CFString, &value) == .success,
        let value, CFGetTypeID(value) == AXUIElementGetTypeID()
      else { return }
      AXUIElementPerformAction(unsafeDowncast(value, to: AXUIElement.self), kAXPressAction as CFString)
    case .minimize:
      AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    case .fullScreen:
      var value: CFTypeRef?
      AXUIElementCopyAttributeValue(element, fullScreenAttribute, &value)
      let isFull = (value as? Bool) ?? false
      AXUIElementSetAttributeValue(element, fullScreenAttribute, isFull ? kCFBooleanFalse : kCFBooleanTrue)
    }
  }

  private static let fullScreenAttribute = "AXFullScreen" as CFString

  private nonisolated static func string(_ element: AXUIElement, _ attribute: String) -> String? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
    return value as? String
  }
}
