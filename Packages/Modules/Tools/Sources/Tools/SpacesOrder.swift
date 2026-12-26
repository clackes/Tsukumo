// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-FileCopyrightText: 2026 Vorssaint
// SPDX-License-Identifier: GPL-3.0-only

// Spaces in a fixed order: the Dock's `mru-spaces` preference set to false. The
// reading (a managed value is never written over), the restore marker and "the user
// took it back" follow Vorssaint's SpacesOrderHold (GPL-3.0-or-later); see
// Docs/RESEARCH-VORSSAINT.md.

import Foundation

/// The Dock reads `mru-spaces` only when it starts, so every write restarts it. The
/// order therefore stays fixed while Tsukumo is closed; what was there before is
/// put back when the user turns it off, turns Tools off or uninstalls Tsukumo.
enum SpacesOrder {
  /// What the Dock's preference says.
  enum Setting: String, Equatable, Sendable {
    /// No value: the system default, which rearranges by recent use.
    case absent
    case on
    case off
    /// Forced by a management profile or not a Boolean: never written over.
    case managed

    init(raw: Any?, isForced: Bool) {
      if isForced {
        self = .managed
      } else if let raw {
        guard let number = raw as? NSNumber else {
          self = .managed
          return
        }
        self = number.boolValue ? .on : .off
      } else {
        self = .absent
      }
    }
  }

  /// What to write when letting go: nil to leave the preference alone.
  enum Restore: Equatable, Sendable {
    case removeKey
    case rearrange
  }

  /// Tsukumo's record of what the Dock had before: `absent`, `on` or `off`.
  static let baselineKey = "tools.baseline.mruSpaces"

  /// Letting go puts the recorded value back only if the preference still reads
  /// as Tsukumo left it: if the user turned rearranging back on in System
  /// Settings meanwhile, their choice stands.
  static func restore(baseline: Setting, current: Setting) -> Restore? {
    guard current == .off else { return nil }
    switch baseline {
    case .absent: return .removeKey
    case .on: return .rearrange
    case .off, .managed: return nil
    }
  }

  // MARK: The Dock

  private static var domain: CFString { "com.apple.dock" as CFString }
  private static var key: CFString { "mru-spaces" as CFString }

  static var current: Setting {
    CFPreferencesAppSynchronize(domain)
    return Setting(raw: CFPreferencesCopyAppValue(key, domain), isForced: CFPreferencesAppValueIsForced(key, domain))
  }

  static var isFixed: Bool { current == .off }
  static var canChange: Bool { current != .managed }

  /// Stops macOS from rearranging Spaces, recording what was there first (once).
  @MainActor
  static func hold(in defaults: UserDefaults = .standard) {
    let current = self.current
    guard current != .managed else { return }
    if defaults.string(forKey: baselineKey) == nil { defaults.set(current.rawValue, forKey: baselineKey) }
    guard current != .off else { return }
    write(false)
  }

  /// From the switch: off asks for rearranging even if it was already off before.
  @MainActor
  static func setFixed(_ fixed: Bool) {
    guard fixed else {
      release()
      if current == .off { write(true) }
      return
    }
    hold()
  }

  /// Puts back what the Dock had before Tsukumo, if Tsukumo holds it.
  @MainActor
  static func release(in defaults: UserDefaults = .standard) {
    guard let raw = defaults.string(forKey: baselineKey) else { return }
    defaults.removeObject(forKey: baselineKey)
    switch restore(baseline: Setting(rawValue: raw) ?? .managed, current: current) {
    case .removeKey: write(nil)
    case .rearrange: write(true)
    case nil: break
    }
  }

  @MainActor
  private static func write(_ value: Bool?) {
    CFPreferencesSetAppValue(key, value.map { ($0 ? kCFBooleanTrue : kCFBooleanFalse) as CFPropertyList }, domain)
    CFPreferencesAppSynchronize(domain)
    // A Dock that quits is started again by the system at once, and reads it.
    let killall = Process()
    killall.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
    killall.arguments = ["Dock"]
    try? killall.run()
  }
}
