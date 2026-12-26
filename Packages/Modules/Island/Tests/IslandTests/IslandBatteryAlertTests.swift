// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import ModuleKit
import Testing

@testable import Island

/// NotchNook's battery cards: 20% and 10%, once each as the battery runs down.
@Suite("Island battery alerts")
@MainActor
struct IslandBatteryAlertTests {
  private func battery(_ percent: Int?, plugged: Bool = false) -> PowerStatus {
    PowerStatus(percent: percent, isCharging: false, isPluggedIn: plugged)
  }

  @Test("crossing 20% and 10% on battery, and only going down")
  func crossing() {
    #expect(BatteryAlert.crossed(from: battery(21), to: battery(20)) == .low)
    #expect(BatteryAlert.crossed(from: battery(20), to: battery(19)) == nil)
    #expect(BatteryAlert.crossed(from: battery(11), to: battery(10)) == .critical)
    // After a sleep it may skip both: the lower one counts.
    #expect(BatteryAlert.crossed(from: battery(25), to: battery(8)) == .critical)
    #expect(BatteryAlert.crossed(from: battery(19), to: battery(21)) == nil)
    #expect(BatteryAlert.crossed(from: battery(50), to: battery(40)) == nil)
  }

  @Test("nothing on power, while charging, or without a battery")
  func quiet() {
    #expect(BatteryAlert.crossed(from: battery(21), to: battery(20, plugged: true)) == nil)
    let charging = PowerStatus(percent: 20, isCharging: true, isPluggedIn: false)
    #expect(BatteryAlert.crossed(from: battery(21), to: charging) == nil)
    #expect(BatteryAlert.crossed(from: battery(nil), to: battery(20)) == nil)
    #expect(BatteryAlert.crossed(from: battery(21), to: battery(nil)) == nil)
  }

  @Test("the notice: the percentage beside the notch, orange then red")
  func notice() {
    let low = BatteryAlert.low.notice(percent: 20)
    #expect(low.short == "20%" && low.tint == .orange && low.actions.isEmpty)
    #expect(BatteryAlert.critical.notice(percent: 9).tint == .red)
  }

  @Test("the battery's level: yellow at 20% or less, red at 10% or less, none on power")
  func level() {
    #expect(battery(21).level == nil)
    #expect(battery(20).level == .low)
    #expect(battery(10).level == .critical)
    #expect(battery(5, plugged: true).level == nil)
  }
}
