// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import IOKit

/// Graphics load and power draw; `nil` where the Mac does not report a value.
public struct PowerReading: Sendable, Equatable {
  /// Busy share of the graphics processor, 0...100.
  public var gpuPercent: Double?
  /// What the whole Mac draws, in watts.
  public var systemWatts: Double?
  /// Into the battery (positive, charging) or out of it (negative).
  public var batteryWatts: Double?
  /// Rated power of the connected adapter.
  public var adapterWatts: Int?

  public init(
    gpuPercent: Double? = nil, systemWatts: Double? = nil, batteryWatts: Double? = nil, adapterWatts: Int? = nil
  ) {
    self.gpuPercent = gpuPercent
    self.systemWatts = systemWatts
    self.batteryWatts = batteryWatts
    self.adapterWatts = adapterWatts
  }

  public var isEmpty: Bool { gpuPercent == nil && systemWatts == nil && batteryWatts == nil }

  /// "Device Utilization %" of each accelerator: the busiest one (Intel Macs may have two).
  static func gpuPercent(from statistics: [[String: Any]]) -> Double? {
    statistics.compactMap { number($0["Device Utilization %"]) }
      .map { Double(min(max($0, 0), 100)) }
      .max()
  }

  /// From the battery's registry properties. Apple silicon reports the whole Mac's
  /// draw in `PowerTelemetryData.SystemLoad` (milliwatts); without it, on battery,
  /// the Mac draws what the battery gives. Battery power is voltage (mV) × current
  /// (mA), the current negative while discharging.
  static func power(fromBattery properties: [String: Any]) -> PowerReading {
    var reading = PowerReading()
    if let millivolts = number(properties["Voltage"]),
      let milliamps = number(properties["InstantAmperage"]) ?? number(properties["Amperage"]),
      millivolts > 0
    {
      reading.batteryWatts = Double(millivolts) * Double(milliamps) / 1_000_000
    }
    let telemetry = properties["PowerTelemetryData"] as? [String: Any]
    if let load = number(telemetry?["SystemLoad"]), load > 0 {
      reading.systemWatts = Double(load) / 1000
    } else if let battery = reading.batteryWatts, battery < 0, properties["ExternalConnected"] as? Bool != true {
      reading.systemWatts = -battery
    }
    if properties["ExternalConnected"] as? Bool == true,
      let adapter = properties["AdapterDetails"] as? [String: Any],
      let watts = number(adapter["Watts"]), watts > 0
    {
      reading.adapterWatts = Int(watts)
    }
    return reading
  }

  /// Registry numbers are 64-bit: `int64Value` keeps the sign of a negative current
  /// that `ioreg` prints as a huge unsigned value.
  private static func number(_ value: Any?) -> Int64? {
    (value as? NSNumber)?.int64Value
  }
}

/// Reads the accelerator's statistics and the battery's telemetry from the IOKit
/// registry: properties the drivers keep up to date, no private API, no
/// permission. All the reads together cost about 75 µs on an M4 (measured on
/// 21 Dec 2026), so they follow the samples while the popover or the panel tab is open.
/// The services are looked up once and released with the reader.
final class PowerReader {
  private let accelerators: [io_object_t]
  private let battery: io_object_t

  /// Battery keys read one by one: the whole property table carries large arrays.
  private static let batteryKeys = [
    "Voltage", "InstantAmperage", "Amperage", "ExternalConnected", "AdapterDetails", "PowerTelemetryData",
  ]

  init() {
    var accelerators: [io_object_t] = []
    var iterator: io_iterator_t = 0
    if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator)
      == KERN_SUCCESS
    {
      while case let service = IOIteratorNext(iterator), service != 0 { accelerators.append(service) }
      IOObjectRelease(iterator)
    }
    self.accelerators = accelerators
    // 0 on Macs without a battery: every read then answers nil.
    battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching("AppleSmartBattery"))
  }

  deinit {
    accelerators.forEach { IOObjectRelease($0) }
    if battery != 0 { IOObjectRelease(battery) }
  }

  /// `battery: false` reads the graphics processor alone (the menu bar readout).
  func read(battery includesBattery: Bool = true) -> PowerReading {
    var properties: [String: Any] = [:]
    if includesBattery, battery != 0 {
      for key in Self.batteryKeys { properties[key] = Self.property(battery, key) }
    }
    var reading = PowerReading.power(fromBattery: properties)
    let statistics = accelerators.compactMap { Self.property($0, "PerformanceStatistics") as? [String: Any] }
    reading.gpuPercent = PowerReading.gpuPercent(from: statistics)
    return reading
  }

  private static func property(_ service: io_object_t, _ key: String) -> Any? {
    IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
  }
}
