// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

// Quit protection, from the Vorssaint inventory (its QuitProtectionService offers a
// hold mode, ⌘W and per-app rules too; Tsukumo keeps the double press of ⌘Q).

import AppKit
import DesignSystem
import ModuleKit
import Observation
import SwiftUI
import Synchronization

/// Quit protection: the first ⌘Q in an app is held back and a hint asks for a second
/// one; a second ⌘Q within `window` quits as usual, and so does holding ⌘Q past it
/// (the key repeat then goes through). The keyboard tap (active,
/// Accessibility) exists only while the option is on, and its handler only compares a
/// key code and a few numbers under a lock.
@MainActor
@Observable
final class QuitGuard {
  enum Status: Equatable {
    case off
    case on
    /// The tap could not be created: Accessibility is not allowed for Tsukumo.
    case needsAccessibility
  }

  private(set) var status = Status.off
  /// After the user turns it on or off, to save the choice.
  @ObservationIgnored var onChange: ((Bool) -> Void)?
  @ObservationIgnored private let inputTaps: InputTapService
  @ObservationIgnored private let resources: ResourceBag
  @ObservationIgnored private let core = QuitGuardCore()
  @ObservationIgnored private var tokens: [ResourceBag.Token] = []
  @ObservationIgnored private var hint: ScreenNotice?

  init(inputTaps: InputTapService, resources: ResourceBag) {
    self.inputTaps = inputTaps
    self.resources = resources
  }

  var isOn: Bool { status == .on }

  func setOn(_ on: Bool) {
    if on { start() } else { stop() }
    onChange?(on)
  }

  func start() {
    guard status != .on else { return }
    let core = self.core
    let handler: InputTapHandler = { [weak self] type, event in
      guard type == .keyDown else { return event }
      let decision = core.decide(
        keyCode: event.getIntegerValueField(.keyboardEventKeycode), flags: event.flags,
        isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
        now: ProcessInfo.processInfo.systemUptime)
      if case .hint(let pid) = decision {
        Task { @MainActor in self?.showHint(for: pid) }
      }
      return decision == .pass ? event : nil
    }
    do {
      let mask = CGEventMask(1) << CGEventType.keyDown.rawValue
      tokens.append(resources.addInputTap(try inputTaps.subscribe(.active, mask: mask, handler: handler)))
    } catch {
      status = .needsAccessibility
      return
    }
    let workspace = NSWorkspace.shared.notificationCenter
    let refresh: @MainActor () -> Void = { [weak self] in self?.updateFrontmost() }
    tokens.append(
      resources.addObserver(NSWorkspace.didActivateApplicationNotification, center: workspace, handler: refresh))
    updateFrontmost()
    status = .on
  }

  func stop() {
    for token in tokens { resources.cancel(token) }
    tokens.removeAll()
    hint?.close()
    hint = nil
    status = .off
  }

  private func updateFrontmost() {
    let app = NSWorkspace.shared.frontmostApplication
    core.setFrontmost(pid: app?.processIdentifier ?? 0, isProtected: app.map(Self.isProtected) ?? false)
  }

  /// Regular apps, except the Finder (no Quit) and Tsukumo itself.
  static func isProtected(_ app: NSRunningApplication) -> Bool {
    app.activationPolicy == .regular && app.processIdentifier != ProcessInfo.processInfo.processIdentifier
      && app.bundleIdentifier != "com.apple.finder"
  }

  private func showHint(for pid: pid_t) {
    guard status == .on else { return }
    let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? ""
    let hint = self.hint ?? ScreenNotice()
    self.hint = hint
    let text = name.isEmpty ? Text("Press ⌘Q again to quit") : Text("Press ⌘Q again to quit \(name)")
    hint.show(symbol: "hand.raised.fill", tint: .orange, text: text, for: QuitGuardCore.window)
  }
}

/// What the tap thread knows and decides. Everything sits behind one lock.
final class QuitGuardCore: Sendable {
  enum Decision: Equatable {
    case pass
    /// Held back, quietly (a key repeat of a held-back press).
    case hold
    /// Held back: show the hint for this app.
    case hint(pid_t)
  }

  struct State {
    var frontPID: pid_t = 0
    var frontIsProtected = false
    /// The app whose first ⌘Q was held back, and when.
    var pending: (pid: pid_t, time: TimeInterval)?
  }

  /// How long the second ⌘Q may take.
  static let window: TimeInterval = 1.5
  static let qKey: Int64 = 12
  private let state = Mutex(State())

  func setFrontmost(pid: pid_t, isProtected: Bool) {
    state.withLock {
      $0.frontPID = pid
      $0.frontIsProtected = isProtected
    }
  }

  func decide(keyCode: Int64, flags: CGEventFlags, isRepeat: Bool, now: TimeInterval) -> Decision {
    // ⌘Q alone: ⌃⌘Q locks the screen, ⌥⌘Q and ⇧⌘Q mean other things.
    let others: CGEventFlags = [.maskShift, .maskControl, .maskAlternate]
    guard keyCode == Self.qKey, flags.contains(.maskCommand), flags.isDisjoint(with: others) else { return .pass }
    return state.withLock { Self.decide(isRepeat: isRepeat, now: now, state: &$0) }
  }

  static func decide(isRepeat: Bool, now: TimeInterval, state: inout State) -> Decision {
    guard state.frontIsProtected else { return .pass }
    let pid = state.frontPID
    let isPending = state.pending.map { $0.pid == pid && now - $0.time <= window } ?? false
    if isRepeat { return isPending ? .hold : .pass }
    if isPending {
      state.pending = nil
      return .pass
    }
    state.pending = (pid, now)
    return .hint(pid)
  }
}
