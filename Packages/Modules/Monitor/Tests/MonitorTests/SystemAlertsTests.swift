// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import Testing

@testable import Monitor

@Suite("Monitor: alerts")
struct SystemAlertsTests {
  @Test("the battery alerts once at 20% and once at 10% while discharging; plugging in resets")
  func battery() {
    var watch = BatteryWatch()
    struct Step {
      let percentage: Int
      let discharging: Bool
      let alert: Int?
    }
    let steps = [
      Step(percentage: 35, discharging: true, alert: nil), Step(percentage: 20, discharging: true, alert: 20),
      Step(percentage: 18, discharging: true, alert: nil), Step(percentage: 9, discharging: true, alert: 10),
      Step(percentage: 5, discharging: true, alert: nil), Step(percentage: 6, discharging: false, alert: nil),
      Step(percentage: 15, discharging: true, alert: 20),
    ]
    for step in steps {
      let alert = watch.update(percentage: step.percentage, discharging: step.discharging)
      #expect(alert == step.alert, "at \(step.percentage)%")
    }
  }

  @Test("a level alerts when it rises, not while it hovers, and again after a quiet while")
  func escalation() {
    var memory = Escalation<SystemAlerts.MemoryLevel>()
    let start = Date(timeIntervalSince1970: 0)
    struct Step {
      let level: SystemAlerts.MemoryLevel
      let minutes: Double
      let alerts: Bool
    }
    let steps = [
      Step(level: .normal, minutes: 0, alerts: false), Step(level: .warning, minutes: 0, alerts: true),
      Step(level: .warning, minutes: 1, alerts: false), Step(level: .critical, minutes: 2, alerts: true),
      Step(level: .warning, minutes: 3, alerts: false), Step(level: .critical, minutes: 20, alerts: true),
      // Back to normal, then warning again: a new episode alerts at once.
      Step(level: .normal, minutes: 21, alerts: false), Step(level: .warning, minutes: 22, alerts: true),
    ]
    for step in steps {
      let alerts = memory.update(step.level, alertsFrom: .warning, now: start.addingTimeInterval(step.minutes * 60))
      #expect(alerts == step.alerts, "at minute \(step.minutes)")
    }
  }

  @Test("preferences saved before a field existed read with the default")
  func preferences() throws {
    let old = try JSONDecoder().decode(SystemAlerts.Preferences.self, from: Data(#"{"heat":false}"#.utf8))
    #expect(old.memory && !old.heat)
    #expect(old.disk && !old.cpu)
  }

  @Test("disk levels: under 10 GB low, under 3 GB critical; a low disk repeats once a day at most")
  func disk() {
    let gigabyte: UInt64 = 1_000_000_000
    #expect(DiskSpace.level(freeBytes: 50 * gigabyte) == 0)
    #expect(DiskSpace.level(freeBytes: 9 * gigabyte) == DiskSpace.low)
    #expect(DiskSpace.level(freeBytes: 2 * gigabyte) == DiskSpace.critical)
    var disk = Escalation<Int>(interval: 24 * 60 * 60)
    let start = Date(timeIntervalSince1970: 0)
    let steps: [(level: Int, seconds: TimeInterval)] = [(1, 0), (1, 960), (2, 1_020), (2, 90_000)]
    var results: [Bool] = []
    for step in steps {
      results.append(disk.update(step.level, alertsFrom: 1, now: start.addingTimeInterval(step.seconds)))
    }
    #expect(results == [true, false, true, true])
  }

  @Test("the processor alerts after two busy minutes, once, then only after calming down and 15 minutes")
  func sustainedLoad() {
    var load = SustainedLoad()
    let start = ContinuousClock.now
    func at(_ seconds: Int) -> ContinuousClock.Instant { start + .seconds(seconds) }
    var alerts: [Int] = []
    // Busy from 0 s, a sample every 5 s.
    for second in stride(from: 0, through: 200, by: 5) where load.update(percent: 95, now: at(second)) {
      alerts.append(second)
    }
    #expect(alerts == [120])
    // Calm, then busy again: armed, but within 15 minutes of the last alert.
    let calmed = load.update(percent: 20, now: at(205))
    #expect(!calmed)
    for second in stride(from: 210, through: 400, by: 5) where load.update(percent: 95, now: at(second)) {
      alerts.append(second)
    }
    #expect(alerts == [120])
    // Between 60% and 85% neither counts nor resets.
    var other = SustainedLoad()
    let mixed: [(Int, Double)] = [(0, 90), (20, 70), (40, 90), (60, 90), (80, 90), (100, 90)]
    let early = mixed.map { second, percent in other.update(percent: percent, now: at(second)) }
    #expect(!early.contains(true))
    let late = other.update(percent: 90, now: at(120))
    #expect(late)
    // A gap in the samples (sleep, item hidden) starts over.
    var gapped = SustainedLoad()
    var fired: [Int] = []
    for second in [0, 20, 100, 120, 140, 160, 180, 200, 220] where gapped.update(percent: 90, now: at(second)) {
      fired.append(second)
    }
    #expect(fired == [220])
  }

  @Test("samples feed the disk alert; it shows once per level and respects its switch")
  @MainActor
  func sampledDisk() {
    var shown: [String] = []
    let alerts = SystemAlerts(batteryWarning: ModuleSettingsStore.shared.batteryWarning) { shown.append($0.title) }
    let gigabyte: UInt64 = 1_000_000_000
    alerts.sampled(cpuPercent: 10, diskFreeBytes: 40 * gigabyte)
    alerts.sampled(cpuPercent: 10, diskFreeBytes: 8 * gigabyte)
    alerts.sampled(cpuPercent: 10, diskFreeBytes: 8 * gigabyte)
    alerts.sampled(cpuPercent: 10, diskFreeBytes: 2 * gigabyte)
    #expect(shown.count == 2)
    alerts.preferences.disk = false
    alerts.sampled(cpuPercent: 10, diskFreeBytes: 40 * gigabyte)
    alerts.sampled(cpuPercent: 10, diskFreeBytes: 8 * gigabyte)
    #expect(shown.count == 2)
  }
}
