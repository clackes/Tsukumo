// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import IOKit.ps
import IOKit.pwr_mgt
import ModuleKit
import Observation
import notify

/// Keep Awake by itself (DESIGN.md §2.7): while one of the chosen apps is open, or while
/// the Mac is connected to power. It listens only while a rule is set (app launches and
/// quits from NSWorkspace, the power source from a notify key) and holds one power
/// assertion only while a rule applies. No timer.
@MainActor
@Observable
final class AutoAwake {
  struct Rules: Codable, Equatable, Sendable {
    /// Bundle identifiers, in the order they were added.
    var apps: [String] = []
    var whileOnPower = false

    init() {}

    init(from decoder: any Decoder) throws {
      let values = try decoder.container(keyedBy: CodingKeys.self)
      apps = (try? values.decodeIfPresent([String].self, forKey: .apps)) ?? []
      whileOnPower = (try? values.decodeIfPresent(Bool.self, forKey: .whileOnPower)) ?? false
    }
  }

  enum Reason: Equatable, Sendable {
    /// The name of the open app.
    case app(String)
    case power
  }

  struct RunningApp: Equatable, Sendable {
    let bundleID: String
    let name: String
  }

  var rules = Rules() {
    didSet {
      guard rules != oldValue else { return }
      onRulesChange?(rules)
      if isStarted { reconfigure() }
    }
  }
  /// Follows Keep Awake's own setting.
  var keepsDisplayOn = true {
    didSet {
      guard keepsDisplayOn != oldValue, assertion != 0 else { return }
      release()
      evaluate()
    }
  }
  /// Why the Mac is being kept awake now; `nil` if no rule applies.
  private(set) var reason: Reason?
  @ObservationIgnored var onRulesChange: ((Rules) -> Void)?
  @ObservationIgnored private let resources: ResourceBag
  @ObservationIgnored private var listeners: [ResourceBag.Token] = []
  @ObservationIgnored private var assertion = IOPMAssertionID(0)
  @ObservationIgnored private var isStarted = false

  init(resources: ResourceBag) {
    self.resources = resources
  }

  /// The first app rule that applies wins over power, so the caption names the app.
  static func reason(for rules: Rules, running: [RunningApp], onPower: Bool) -> Reason? {
    if let app = running.first(where: { rules.apps.contains($0.bundleID) }) { return .app(app.name) }
    return rules.whileOnPower && onPower ? .power : nil
  }

  func start() {
    isStarted = true
    reconfigure()
  }

  func stop() {
    isStarted = false
    removeListeners()
    release()
    reason = nil
  }

  private func reconfigure() {
    removeListeners()
    if !rules.apps.isEmpty {
      let center = NSWorkspace.shared.notificationCenter
      for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
        listeners.append(resources.addObserver(name, center: center) { [weak self] in self?.evaluate() })
      }
    }
    if rules.whileOnPower {
      var token: Int32 = 0
      let status = notify_register_dispatch("com.apple.system.powersources.source", &token, .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.evaluate() }
      }
      if status == UInt32(NOTIFY_STATUS_OK) {
        listeners.append(resources.add(.observer) { notify_cancel(token) })
      }
    }
    evaluate()
  }

  private func removeListeners() {
    for token in listeners { resources.cancel(token) }
    listeners = []
  }

  private func evaluate() {
    let running =
      rules.apps.isEmpty
      ? []
      : NSWorkspace.shared.runningApplications.compactMap { app -> RunningApp? in
        guard !app.isTerminated, let id = app.bundleIdentifier else { return nil }
        return RunningApp(bundleID: id, name: app.localizedName ?? id)
      }
    let next = Self.reason(for: rules, running: running, onPower: rules.whileOnPower && Self.isOnPower())
    if next != reason { reason = next }
    if next == nil {
      release()
    } else if assertion == 0 {
      hold()
    }
  }

  private func hold() {
    let type =
      keepsDisplayOn ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
    var id = IOPMAssertionID(0)
    let result = IOPMAssertionCreateWithName(
      type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Tsukumo Keep Awake (automatic)" as CFString, &id)
    if result == kIOReturnSuccess { assertion = id }
  }

  private func release() {
    guard assertion != 0 else { return }
    IOPMAssertionRelease(assertion)
    assertion = 0
  }

  /// The power adapter is what powers the Mac now (always, on a Mac without a battery).
  private static func isOnPower() -> Bool {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
      let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
    else { return false }
    return (type as String) == kIOPMACPowerKey
  }
}
