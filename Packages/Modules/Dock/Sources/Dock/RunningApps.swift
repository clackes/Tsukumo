// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit

/// The running apps the dock shows (regular apps with a bundle identifier, in launch
/// order) and the ones still launching, which bounce. Events only, no polling:
/// `NSWorkspace` launch and quit notifications, and the KVO of `runningApplications`,
/// which reports a new app before it has finished launching.
@MainActor
final class RunningApps {
  private(set) var apps: [RunningApp] = []
  /// Bundle identifiers of apps between their start and `didLaunchApplication`.
  private(set) var launching: Set<String> = []
  var onChange: (() -> Void)?
  /// Whether the front app and hidden apps are followed (only while the dock marks
  /// them, so switching apps costs nothing otherwise).
  var tracksState = false {
    didSet { if tracksState != oldValue { reload() } }
  }
  /// Apps the dock opened that have not appeared yet, with when they were clicked.
  private var pending: [String: Date] = [:]
  /// An app that never appears stops bouncing after this long.
  static let pendingLimit: TimeInterval = 30
  private var observation: NSKeyValueObservation?
  private weak var resources: ResourceBag?

  func start(resources: ResourceBag) {
    self.resources = resources
    let center = NSWorkspace.shared.notificationCenter
    resources.addObserver(NSWorkspace.didLaunchApplicationNotification, center: center) { [weak self] in
      self?.reload()
    }
    resources.addObserver(NSWorkspace.didTerminateApplicationNotification, center: center) { [weak self] in
      self?.reload()
    }
    for name in [
      NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification,
      NSWorkspace.didUnhideApplicationNotification,
    ] {
      resources.addObserver(name, center: center) { [weak self] in
        if self?.tracksState == true { self?.reload() }
      }
    }
    observation = NSWorkspace.shared.observe(\.runningApplications, options: [.new]) { _, _ in
      Task { @MainActor [weak self] in self?.reload() }
    }
    resources.add(.observer) { [weak self] in
      self?.observation?.invalidate()
      self?.observation = nil
    }
    reload()
  }

  /// Marks an app the dock itself is opening: it bounces from the click.
  func willLaunch(_ bundleID: String) {
    pending[bundleID] = Date()
    let limit = Self.pendingLimit
    resources?.addTask(
      Task { [weak self] in
        try? await Task.sleep(for: .seconds(limit))
        self?.reload()
      })
    reload()
  }

  func reload() {
    let current = NSWorkspace.shared.runningApplications.compactMap { app -> RunningApp? in
      guard app.activationPolicy == .regular, let bundleID = app.bundleIdentifier else { return nil }
      return RunningApp(
        bundleID: bundleID, name: app.localizedName ?? bundleID, isFinishedLaunching: app.isFinishedLaunching,
        isActive: tracksState && app.isActive, isHidden: tracksState && app.isHidden)
    }
    let state = Self.launchState(running: current, pending: pending, now: Date())
    pending = state.pending
    guard current != apps || state.launching != launching else { return }
    apps = current
    launching = state.launching
    onChange?()
  }

  /// Apps still launching: those that have appeared but not finished, plus the ones
  /// the dock opened that have not appeared yet (for at most `pendingLimit`).
  static func launchState(
    running: [RunningApp], pending: [String: Date], now: Date
  ) -> (launching: Set<String>, pending: [String: Date]) {
    let appeared = Set(running.map(\.bundleID))
    let waiting = pending.filter { !appeared.contains($0.key) && now.timeIntervalSince($0.value) < pendingLimit }
    let starting = running.filter { !$0.isFinishedLaunching }.map(\.bundleID)
    return (Set(starting).union(waiting.keys), waiting)
  }
}
