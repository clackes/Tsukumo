// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Monitor

@Suite("Monitor GPU and power")
struct PowerReaderTests {
  /// Values read from an M4 MacBook Air charging from a 60 W adapter (21 Dec 2026).
  private let charging: [String: Any] = [
    "Voltage": 12515, "InstantAmperage": 2865, "Amperage": 2865, "ExternalConnected": true,
    "AdapterDetails": ["Watts": 60, "Name": "60W USB-C Power Adapter"],
    "PowerTelemetryData": ["SystemLoad": 10914, "SystemPowerIn": 46347, "BatteryPower": 35433],
  ]

  @Test("on the adapter: the Mac's load, the battery charging and the adapter's rating")
  func chargingReading() {
    let reading = PowerReading.power(fromBattery: charging)
    #expect(reading.systemWatts == 10.914)
    #expect(abs((reading.batteryWatts ?? 0) - 35.855) < 0.001)
    #expect(reading.adapterWatts == 60)
  }

  @Test("on battery without telemetry the Mac draws what the battery gives")
  func dischargingWithoutTelemetry() {
    let reading = PowerReading.power(fromBattery: [
      "Voltage": 12000, "Amperage": -700, "ExternalConnected": false, "AdapterDetails": ["Watts": 60],
    ])
    #expect(reading.batteryWatts == -8.4)
    #expect(reading.systemWatts == 8.4)
    // A stale adapter record does not count once it is unplugged.
    #expect(reading.adapterWatts == nil)
  }

  @Test("a negative current stored as an unsigned 64-bit number keeps its sign")
  func unsignedCurrent() {
    let current = NSNumber(value: UInt64(bitPattern: -1500))
    let reading = PowerReading.power(fromBattery: ["Voltage": 10000, "InstantAmperage": current])
    #expect(reading.batteryWatts == -15)
  }

  @Test("no battery, zero load: nothing to show")
  func noBattery() {
    #expect(PowerReading.power(fromBattery: [:]).isEmpty)
    let idle = PowerReading.power(fromBattery: ["PowerTelemetryData": ["SystemLoad": 0]])
    #expect(idle.systemWatts == nil)
  }

  @Test("GPU: the busiest accelerator, clamped to 0...100")
  func gpu() {
    #expect(PowerReading.gpuPercent(from: []) == nil)
    #expect(PowerReading.gpuPercent(from: [["Renderer Utilization %": 4]]) == nil)
    #expect(PowerReading.gpuPercent(from: [["Device Utilization %": 59]]) == 59)
    #expect(PowerReading.gpuPercent(from: [["Device Utilization %": 12], ["Device Utilization %": 140]]) == 100)
  }

  @Test("watts: one decimal, a sign when asked, never -0.0")
  func wattsFormat() {
    let us = Locale(identifier: "en_US")
    #expect(MonitorFormat.watts(10.914, locale: us) == "10.9 W")
    #expect(MonitorFormat.watts(35.855, signed: true, locale: us) == "+35.9 W")
    #expect(MonitorFormat.watts(-8.4, signed: true, locale: us) == "-8.4 W")
    #expect(MonitorFormat.watts(-0.01, signed: true, locale: us) == "0.0 W")
    #expect(MonitorFormat.watts(120.4, locale: us) == "120 W")
    #expect(MonitorFormat.watts(4.31, locale: Locale(identifier: "it_IT")) == "4,3 W")
  }

  @Test("chips: GPU, Mac, battery in this order, only those with a value")
  func entries() {
    #expect(MonitorFormat.powerEntries(nil).isEmpty)
    let us = Locale(identifier: "en_US")
    let all = MonitorFormat.powerEntries(
      PowerReading(gpuPercent: 58.6, systemWatts: 10.9, batteryWatts: -3), locale: us)
    #expect(all.map(\.kind) == [.gpu, .mac, .battery])
    #expect(all.map(\.value) == ["59%", "10.9 W", "-3.0 W"])
    #expect(all.last?.symbol == "battery.75percent")
    let desktop = MonitorFormat.powerEntries(PowerReading(gpuPercent: 3), locale: us)
    #expect(desktop.map(\.kind) == [.gpu])
  }
}
