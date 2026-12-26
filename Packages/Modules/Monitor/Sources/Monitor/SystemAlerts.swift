// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import ModuleKit
import Observation
import notify

/// Alerts for the moments that matter (DESIGN.md §2.3, from the Vorssaint inventory):
/// memory running low, the Mac running hot, the battery at 20% and 10% come from system
/// events (a memory-pressure source, the thermal-state notification, the power-source
/// percentage notification). Disk space and a processor busy for minutes use the values
/// Monitor already samples for its menu bar item, so they add no reads of their own and
/// work only while Monitor samples. They show as cards under the notch when the Island is
/// on (with Activity Monitor, or Storage for the disk; `SystemAlertActions`), otherwise
/// as a pill on screen.
@MainActor
@Observable
final class SystemAlerts {
  struct Preferences: Codable, Equatable, Sendable {
    var memory = true
    var heat = true
    var disk = true
    /// Off by default: a long build keeps the processor busy on purpose.
    var cpu = false

    init() {}

    init(from decoder: any Decoder) throws {
      let values = try decoder.container(keyedBy: CodingKeys.self)
      memory = try values.decodeIfPresent(Bool.self, forKey: .memory) ?? true
      heat = try values.decodeIfPresent(Bool.self, forKey: .heat) ?? true
      disk = try values.decodeIfPresent(Bool.self, forKey: .disk) ?? true
      cpu = try values.decodeIfPresent(Bool.self, forKey: .cpu) ?? false
    }
  }

  var preferences = Preferences() { didSet { if preferences != oldValue { onChange?(preferences) } } }
  @ObservationIgnored var onChange: ((Preferences) -> Void)?
  /// The app's one choice, shared with Notch Island.
  @ObservationIgnored private let batteryWarning: BatteryWarning
  @ObservationIgnored private let notify: (NotchAlert) -> Void
  @ObservationIgnored private var memorySource: DispatchSourceMemoryPressure?
  @ObservationIgnored private var memory = Escalation<MemoryLevel>()
  @ObservationIgnored private var heat = Escalation<Int>()
  @ObservationIgnored private var battery = BatteryWatch()
  /// Low disk space stays low for days: the same level repeats once a day at most.
  @ObservationIgnored private var disk = Escalation<Int>(interval: 24 * 60 * 60)
  @ObservationIgnored private var load = SustainedLoad()
  @ObservationIgnored private var naming: Task<Void, Never>?

  init(batteryWarning: BatteryWarning, notify: @escaping (NotchAlert) -> Void) {
    self.batteryWarning = batteryWarning
    self.notify = notify
  }

  func start(resources: ResourceBag) {
    let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
    source.setEventHandler { [weak self, weak source] in
      guard let event = source?.data else { return }
      MainActor.assumeIsolated { self?.memoryChanged(MemoryLevel(event)) }
    }
    source.activate()
    memorySource = source
    resources.add(.observer) { source.cancel() }

    resources.addObserver(ProcessInfo.thermalStateDidChangeNotification) { [weak self] in
      self?.heatChanged(ProcessInfo.processInfo.thermalState)
    }

    var token: Int32 = 0
    let status = notify_register_dispatch("com.apple.system.powersources.percent", &token, .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.batteryChanged() }
    }
    if status == UInt32(NOTIFY_STATUS_OK) {
      resources.add(.observer) { notify_cancel(token) }
    }
    batteryChanged()
  }

  // MARK: Events

  enum MemoryLevel: Int, Comparable, Sendable {
    case normal, warning, critical

    init(_ event: DispatchSource.MemoryPressureEvent) {
      self = event.contains(.critical) ? .critical : event.contains(.warning) ? .warning : .normal
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
  }

  private func memoryChanged(_ level: MemoryLevel) {
    guard memory.update(level, alertsFrom: .warning, now: Date()), preferences.memory else { return }
    let critical = level == .critical
    let title = critical ? String(localized: "Memory is almost full") : String(localized: "Memory is running low")
    notify(
      NotchAlert(
        symbol: "memorychip", short: "RAM", title: title, tint: critical ? .red : .orange,
        actions: [SystemAlertActions.activityMonitor]))
  }

  private func heatChanged(_ state: ProcessInfo.ThermalState) {
    let serious = ProcessInfo.ThermalState.serious.rawValue
    guard heat.update(state.rawValue, alertsFrom: serious, now: Date()), preferences.heat else { return }
    let critical = state == .critical
    let title =
      critical ? String(localized: "The Mac is very hot and slows down") : String(localized: "The Mac is running hot")
    notify(
      NotchAlert(
        symbol: "thermometer.high", short: String(localized: "Hot"), title: title, tint: critical ? .red : .orange,
        actions: [SystemAlertActions.activityMonitor]))
  }

  // MARK: From Monitor's samples

  /// Called after each sample Monitor takes (every 5 s at rest, every second while seen).
  func sampled(cpuPercent: Double?, diskFreeBytes: UInt64?, now: ContinuousClock.Instant = .now) {
    if let free = diskFreeBytes { diskChanged(DiskSpace.level(freeBytes: free)) }
    if let cpuPercent, load.update(percent: cpuPercent, now: now), preferences.cpu { announceBusyProcessor() }
  }

  private func diskChanged(_ level: Int) {
    guard disk.update(level, alertsFrom: DiskSpace.low, now: Date()), preferences.disk else { return }
    let critical = level >= DiskSpace.critical
    let title = critical ? String(localized: "The disk is almost full") : String(localized: "Disk space is running low")
    let short = String(localized: "Disk")
    notify(
      NotchAlert(
        symbol: "internaldrive", short: short, title: title, tint: critical ? .red : .orange,
        actions: [SystemAlertActions.storage]))
  }

  /// Names the app behind it: two reads of the busiest apps a second apart, once.
  private func announceBusyProcessor() {
    naming?.cancel()
    naming = Task { [weak self] in
      let reader = SlowReaders()
      _ = await reader.topApps()
      try? await Task.sleep(for: .seconds(1))
      guard !Task.isCancelled, let self else { return }
      let title: String
      if let app = await reader.topApps()?.first {
        title = String(localized: "\(app.name) is keeping the processor busy (\(Int(app.cpuPercent.rounded()))%)")
      } else {
        title = String(localized: "The processor has been busy for minutes")
      }
      notify(
        NotchAlert(
          symbol: "cpu", short: "CPU", title: title, tint: .orange, actions: [SystemAlertActions.activityMonitor]))
    }
  }

  private func batteryChanged() {
    guard let reading = SystemMetricsReader.readBattery(),
      let threshold = battery.update(percentage: reading.percentage, discharging: reading.state == .discharging),
      batteryWarning.isOn
    else { return }
    notify(
      NotchAlert(
        symbol: threshold <= 10 ? "battery.0percent" : "battery.25percent", short: "\(reading.percentage)%",
        title: String(localized: "Battery at \(reading.percentage)%"), tint: threshold <= 10 ? .red : .orange))
  }
}

/// A level that alerts when it reaches `alertsFrom` or goes higher, and again at the
/// same level only after a quiet `interval`: a level that hovers does not nag.
struct Escalation<Level: Comparable & Sendable>: Sendable {
  private(set) var alerted: Level?
  private var at = Date.distantPast
  let interval: TimeInterval

  init(interval: TimeInterval = 15 * 60) {
    self.interval = interval
  }

  mutating func update(_ level: Level, alertsFrom threshold: Level, now: Date) -> Bool {
    guard level >= threshold else {
      alerted = nil
      return false
    }
    if let alerted, level <= alerted, now.timeIntervalSince(at) < interval { return false }
    alerted = level
    at = now
    return true
  }
}

/// The battery alerts once at 20% and once at 10% while discharging; plugging in resets.
struct BatteryWatch: Sendable {
  static let thresholds = [20, 10]
  private(set) var alerted: Int?

  /// The threshold just crossed, if one was.
  mutating func update(percentage: Int, discharging: Bool) -> Int? {
    guard discharging else {
      alerted = nil
      return nil
    }
    guard let threshold = Self.thresholds.last(where: { percentage <= $0 }) else { return nil }
    if let alerted, threshold >= alerted { return nil }
    alerted = threshold
    return threshold
  }
}

/// Free space on the startup disk, in levels: 0 fine, 1 under 10 GB, 2 under 3 GB.
enum DiskSpace {
  static let low = 1
  static let critical = 2
  private static let gigabyte: UInt64 = 1_000_000_000

  static func level(freeBytes: UInt64) -> Int {
    freeBytes < 3 * gigabyte ? critical : freeBytes < 10 * gigabyte ? low : 0
  }
}

/// The processor above 85% for two minutes alerts once; it must fall under 60% before it
/// can alert again, and alerts are 15 minutes apart at least. A gap in the samples
/// (sleep, item hidden) starts over.
struct SustainedLoad: Sendable {
  static let high = 85.0
  static let calm = 60.0
  static let duration: Duration = .seconds(120)
  static let quiet: Duration = .seconds(15 * 60)
  static let gap: Duration = .seconds(30)

  private var since: ContinuousClock.Instant?
  private var last: ContinuousClock.Instant?
  private var alertedAt: ContinuousClock.Instant?
  private var armed = true

  mutating func update(percent: Double, now: ContinuousClock.Instant) -> Bool {
    if let last, now - last > Self.gap { since = nil }
    last = now
    if percent < Self.calm {
      since = nil
      armed = true
      return false
    }
    guard percent >= Self.high else { return false }
    let start = since ?? now
    since = start
    guard armed, now - start >= Self.duration else { return false }
    if let alertedAt, now - alertedAt < Self.quiet { return false }
    armed = false
    alertedAt = now
    return true
  }
}
