// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import ModuleKit
import SwiftUI

/// NotchNook's battery cards: as the battery runs down on its own, a notice beside the
/// notch at 20% (orange) and at 10% (red), each once per discharge; in the open island
/// the battery turns yellow, then red. Read from the same power notifications as the
/// charging notice: nothing is polled.
enum BatteryAlert: Int, Equatable, Sendable {
  case low = 20
  case critical = 10

  /// The level the battery just went down to, if it crossed one while on battery.
  static func crossed(from old: PowerStatus, to new: PowerStatus) -> BatteryAlert? {
    guard !new.isPluggedIn, !new.isCharging, let now = new.percent, let before = old.percent, now < before
    else { return nil }
    if before > critical.rawValue, now <= critical.rawValue { return .critical }
    if before > low.rawValue, now <= low.rawValue { return .low }
    return nil
  }

  func notice(percent: Int) -> NotchAlert {
    NotchAlert(
      symbol: self == .critical ? "battery.0percent" : "battery.25percent", short: "\(percent)%",
      title: String(localized: "Low battery: \(percent)% left"), tint: self == .critical ? .red : .orange)
  }
}

extension PowerStatus {
  /// How low the battery is, on battery: nil above 20% or on power.
  var level: BatteryAlert? {
    guard !isPluggedIn, let percent else { return nil }
    if percent <= BatteryAlert.critical.rawValue { return .critical }
    return percent <= BatteryAlert.low.rawValue ? .low : nil
  }

  /// The battery's colour in the open island: green on power, yellow at 20% or less,
  /// red at 10% or less, white otherwise.
  var tint: AnyShapeStyle {
    if isPluggedIn { return AnyShapeStyle(.green) }
    switch level {
    case .critical: return AnyShapeStyle(.red)
    case .low: return AnyShapeStyle(.yellow)
    case nil: return AnyShapeStyle(.white)
    }
  }
}

extension IslandModule {
  func announceBattery(from old: PowerStatus, to new: PowerStatus) {
    guard batteryWarning.isOn, let alert = BatteryAlert.crossed(from: old, to: new),
      let percent = new.percent
    else { return }
    show(.alert(alert.notice(percent: percent)), for: Self.eventActivityDuration)
  }

  /// The app's one choice, shared with Monitor.
  var batteryWarning: BatteryWarning { context.settings.batteryWarning }
}
