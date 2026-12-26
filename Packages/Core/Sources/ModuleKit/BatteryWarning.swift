// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Observation

/// The low battery warning, one choice for the whole app: Notch Island and Monitor can
/// both give it, and their Settings pages show this same switch.
@MainActor
@Observable
public final class BatteryWarning {
  public var isOn: Bool { didSet { if isOn != oldValue { defaults.set(isOn, forKey: key) } } }
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let key: String

  init(defaults: UserDefaults, prefix: String) {
    self.defaults = defaults
    key = "\(prefix).shared.batteryWarning"
    if let saved = defaults.object(forKey: key) as? Bool {
      isOn = saved
      return
    }
    isOn = Self.former(defaults: defaults, prefix: prefix)
    defaults.set(isOn, forKey: key)
  }

  /// Each module used to have its own switch, on by default. The warning came when a
  /// module that was on had it on: so it stays. With both modules off, either will do.
  private static func former(defaults: UserDefaults, prefix: String) -> Bool {
    struct Alerts: Decodable { var battery: Bool? }
    let decoder = JSONDecoder()
    let island = defaults.data(forKey: "\(prefix).island.batteryAlerts")
      .flatMap { try? decoder.decode(Bool.self, from: $0) }
    let monitor = defaults.data(forKey: "\(prefix).monitor.alerts")
      .flatMap { try? decoder.decode(Alerts.self, from: $0) }?.battery
    let enabled = Set(defaults.stringArray(forKey: "enabledModules") ?? [])
    let choices = ["island": island ?? true, "monitor": monitor ?? true]
    let inUse = choices.filter { enabled.contains($0.key) }
    return (inUse.isEmpty ? choices : inUse).values.contains(true)
  }
}
