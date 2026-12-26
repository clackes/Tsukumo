// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ApplicationServices
import ModuleKit
import Observation

/// Dock clicks (DESIGN.md §2.7, from the Vorssaint inventory): clicking the Dock icon of
/// the app already in front hides it, as on the Windows taskbar; clicking it again brings
/// it back (the Dock does that by itself). While on, two global monitors see mouse down
/// and up; a click is looked at only near the bottom, left or right edge of a screen
/// (wherever the Dock may be), and then one Accessibility hit test (under a millisecond)
/// tells whether it landed on a Dock icon, and whose. Off by default; nothing runs while off.
@MainActor
@Observable
final class DockClicks {
  enum Status: Equatable {
    case off
    case on
    case needsAccessibility
  }

  private(set) var status = Status.off
  var isOn: Bool { status != .off }
  @ObservationIgnored var onChange: ((Bool) -> Void)?
  @ObservationIgnored private let resources: ResourceBag
  @ObservationIgnored private var monitors: [ResourceBag.Token] = []
  @ObservationIgnored private var press: Press?

  /// A press on a Dock icon: where, which app, and whether that app was in front.
  private struct Press {
    let point: CGPoint
    let app: URL
    let wasFrontmost: Bool
  }

  /// How far from the edge a click can be on the Dock: the largest icons, magnified.
  static let band: CGFloat = 160
  /// More than this between down and up is a drag (moving or removing the icon).
  static let slop: CGFloat = 4

  init(resources: ResourceBag) {
    self.resources = resources
  }

  func setOn(_ on: Bool) {
    if on { start() } else { stop() }
    onChange?(on)
  }

  func start() {
    stop()
    guard AXIsProcessTrusted() else {
      status = .needsAccessibility
      return
    }
    do {
      monitors.append(
        try resources.addGlobalMonitor(matching: .leftMouseDown) { [weak self] _ in self?.mouseDown() })
      monitors.append(try resources.addGlobalMonitor(matching: .leftMouseUp) { [weak self] _ in self?.mouseUp() })
      status = .on
    } catch {
      stop()
    }
  }

  func stop() {
    for token in monitors { resources.cancel(token) }
    monitors = []
    press = nil
    status = .off
  }

  /// A click close enough to an edge where the Dock can sit; AppKit coordinates.
  static func isNearDockEdge(_ point: CGPoint, screen: CGRect) -> Bool {
    guard screen.contains(point) else { return false }
    return point.y - screen.minY <= band || point.x - screen.minX <= band || screen.maxX - point.x <= band
  }

  /// Hide only a plain click (no drag) on the icon of the app that was already in front
  /// and has a window on screen; an app with no window keeps the Dock's own behaviour.
  static func shouldHide(clicked: URL, frontmost: URL?, moved: CGFloat, hasWindows: Bool) -> Bool {
    moved <= slop && hasWindows && clicked.standardizedFileURL == frontmost?.standardizedFileURL
  }

  private func mouseDown() {
    press = nil
    let point = NSEvent.mouseLocation
    guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }),
      Self.isNearDockEdge(point, screen: screen.frame),
      let app = Self.dockItem(at: point)
    else { return }
    let frontmost = NSWorkspace.shared.frontmostApplication?.bundleURL
    press = Press(point: point, app: app, wasFrontmost: app.standardizedFileURL == frontmost?.standardizedFileURL)
  }

  private func mouseUp() {
    guard let press else { return }
    self.press = nil
    let point = NSEvent.mouseLocation
    let moved = hypot(point.x - press.point.x, point.y - press.point.y)
    guard press.wasFrontmost,
      let app = NSWorkspace.shared.runningApplications.first(where: {
        $0.bundleURL?.standardizedFileURL == press.app.standardizedFileURL
      }),
      Self.shouldHide(
        clicked: press.app, frontmost: app.bundleURL, moved: moved, hasWindows: Self.hasWindows(app.processIdentifier))
    else { return }
    // After the Dock has handled its own click.
    Task {
      try? await Task.sleep(for: .milliseconds(120))
      app.hide()
    }
  }

  /// The app whose Dock icon is under the point, through the system-wide AX element.
  private static func dockItem(at point: CGPoint) -> URL? {
    guard let height = NSScreen.screens.first?.frame.height,
      let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
    else { return nil }
    let systemWide = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(systemWide, 0.1)
    var hit: AXUIElement?
    // AX uses top-left coordinates on the main screen.
    guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(height - point.y), &hit) == .success,
      let hit
    else { return nil }
    var pid: pid_t = 0
    guard AXUIElementGetPid(hit, &pid) == .success, pid == dock.processIdentifier else { return nil }
    var subrole: CFTypeRef?
    var url: CFTypeRef?
    guard AXUIElementCopyAttributeValue(hit, kAXSubroleAttribute as CFString, &subrole) == .success,
      subrole as? String == "AXApplicationDockItem",
      AXUIElementCopyAttributeValue(hit, kAXURLAttribute as CFString, &url) == .success
    else { return nil }
    return url as? URL
  }

  /// A normal window of the app on screen (this Space).
  private static func hasWindows(_ pid: pid_t) -> Bool {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return false }
    return list.contains { info in
      info[kCGWindowOwnerPID as String] as? pid_t == pid && info[kCGWindowLayer as String] as? Int == 0
    }
  }
}
