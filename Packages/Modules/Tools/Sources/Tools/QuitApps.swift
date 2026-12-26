// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation

/// An app the Quit list offers: a regular app with a Dock icon, never Tsukumo or
/// the Finder (which macOS keeps running).
struct QuitCandidate: Identifiable, Equatable, Sendable {
  let pid: pid_t
  let name: String
  let bundleID: String?
  var id: pid_t { pid }

  /// What the list needs to know about a running app.
  struct RunningApp: Sendable {
    let pid: pid_t
    let name: String?
    let bundleID: String?
    let isRegular: Bool
  }

  static func candidates(from apps: [RunningApp], ownPID: pid_t) -> [QuitCandidate] {
    apps.compactMap { app in
      guard app.isRegular, app.pid != ownPID, app.bundleID != "com.apple.finder", let name = app.name else {
        return nil
      }
      return QuitCandidate(pid: app.pid, name: name, bundleID: app.bundleID)
    }
    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  @MainActor
  static func running() -> [QuitCandidate] {
    candidates(
      from: NSWorkspace.shared.runningApplications.map {
        RunningApp(
          pid: $0.processIdentifier, name: $0.localizedName, bundleID: $0.bundleIdentifier,
          isRegular: $0.activationPolicy == .regular)
      },
      ownPID: ProcessInfo.processInfo.processIdentifier)
  }

  /// Asks the app to quit, as ⌘Q does: unsaved documents still ask first.
  @MainActor
  @discardableResult
  static func quit(_ pid: pid_t) -> Bool {
    NSRunningApplication(processIdentifier: pid)?.terminate() ?? false
  }
}
