// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ApplicationServices

/// Whether the desktop in front shows a full-screen app. With Accessibility, the front
/// app's focused window says so (`AXFullScreen`): on a screen with a notch a full-screen
/// window stops under the menu bar's band, as big as a zoomed one, so its size alone
/// cannot tell (seen live, 23 Dec 2026). Otherwise, and for borderless windows such as
/// games, a window of the normal layer covering the whole screen counts.
/// `CGWindowListCopyWindowInfo` gives windows' bounds without Screen Recording. Read
/// when the desktop or the front app changes.
public enum FullScreenSpace {
  /// `screen` in window-list coordinates (top left origin); `windows` as the window
  /// list gives them. Tsukumo's own windows do not count.
  public static func isShowing(on screen: CGRect, windows: [[String: Any]], ownPID: pid_t) -> Bool {
    windows.contains { window in
      guard (window[kCGWindowLayer as String] as? Int) == 0,
        (window[kCGWindowOwnerPID as String] as? pid_t) != ownPID,
        ((window[kCGWindowAlpha as String] as? Double) ?? 1) > 0,
        let bounds = window[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary)
      else { return false }
      return rect.integral == screen.integral
    }
  }

  /// On `screen` (the main one when nil: where the dock is). The front window is asked
  /// first; then the windows covering that screen.
  @MainActor
  public static func isShowingNow(on screen: NSScreen? = nil) -> Bool {
    guard let screen = screen ?? NSScreen.screens.first, let primary = NSScreen.screens.first else { return false }
    let area = windowListRect(of: screen.frame, primaryHeight: primary.frame.height)
    if frontWindowIsFullScreen(on: area) { return true }
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
    return isShowing(on: area, windows: windows, ownPID: ProcessInfo.processInfo.processIdentifier)
  }

  /// A screen's frame (bottom left origin, from the primary screen) in the window
  /// list's coordinates (top left origin of the primary screen).
  public static func windowListRect(of frame: CGRect, primaryHeight: CGFloat) -> CGRect {
    CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
  }

  /// The front app's focused window is in full screen on `area` (window-list
  /// coordinates), read through Accessibility (never asked for here: without it the
  /// answer is no).
  @MainActor
  private static func frontWindowIsFullScreen(on area: CGRect) -> Bool {
    guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication,
      app.processIdentifier != ProcessInfo.processInfo.processIdentifier
    else { return false }
    let element = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(element, 0.25)
    var window: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window) == .success,
      let window, CFGetTypeID(window) == AXUIElementGetTypeID()
    else { return false }
    let focused = unsafeDowncast(window, to: AXUIElement.self)
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(focused, "AXFullScreen" as CFString, &value)
    guard (value as? Bool) == true else { return false }
    // On another screen it leaves this one alone; without a position, it counts.
    var position: CFTypeRef?
    var origin = CGPoint.zero
    guard AXUIElementCopyAttributeValue(focused, kAXPositionAttribute as CFString, &position) == .success,
      let position, CFGetTypeID(position) == AXValueGetTypeID(),
      AXValueGetValue(unsafeDowncast(position, to: AXValue.self), .cgPoint, &origin)
    else { return true }
    return area.insetBy(dx: -1, dy: -1).contains(origin)
  }
}
