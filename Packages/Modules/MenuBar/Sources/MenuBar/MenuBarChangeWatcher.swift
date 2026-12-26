// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// Tells the Settings page when the user may have changed the menu bar by hand:
/// a ⌘-drag released in the menu bar, or coming back to Tsukumo from System
/// Settings. It lives only while the page is visible: one mouse-up monitor
/// (no `.mouseMoved`) and one notification, no polling.
@MainActor
final class MenuBarChangeWatcher {
  private var monitor: Any?
  private var activation: NSObjectProtocol?
  private var pending: Task<Void, Never>?

  func start(onChange: @escaping @MainActor () async -> Void) {
    stop()
    monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
      guard event.modifierFlags.contains(.command) else { return }
      let location = NSEvent.mouseLocation
      MainActor.assumeIsolated {
        guard Self.isInMenuBar(location) else { return }
        // The bar settles with an animation: read it once it is still.
        self?.schedule(after: .milliseconds(600), onChange)
      }
    }
    activation = NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.schedule(after: .zero, onChange) }
    }
  }

  func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    if let activation { NotificationCenter.default.removeObserver(activation) }
    pending?.cancel()
    monitor = nil
    activation = nil
    pending = nil
  }

  private func schedule(after delay: Duration, _ onChange: @escaping @MainActor () async -> Void) {
    pending?.cancel()
    pending = Task {
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      await onChange()
    }
  }

  /// Point in AppKit coordinates inside the menu bar of any screen.
  static func isInMenuBar(_ point: CGPoint) -> Bool {
    NSScreen.screens.contains { screen in
      let barHeight = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
      return screen.frame.contains(point) && point.y >= screen.frame.maxY - barHeight
    }
  }
}
