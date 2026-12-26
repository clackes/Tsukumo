// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Testing

@testable import Monitor

@Suite("Monitor widget status words")
struct MonitorWidgetStatusTests {
  @Test("CPU and memory say how busy they are, as Swivora's tiles")
  func usage() {
    #expect(MonitorWidgetStatus(kind: .cpu, percent: 9) == .light)
    #expect(MonitorWidgetStatus(kind: .cpu, percent: 32) == .moderate)
    #expect(MonitorWidgetStatus(kind: .cpu, percent: 70) == .high)
    #expect(MonitorWidgetStatus(kind: .cpu, percent: 95) == .veryHigh)
    #expect(MonitorWidgetStatus(kind: .memory, percent: 40) == .moderate)
    #expect(MonitorWidgetStatus(kind: .memory, percent: 86) == .veryHigh)
  }

  @Test("the disk says how full it is")
  func disk() {
    #expect(MonitorWidgetStatus(kind: .disk, percent: 50) == .plentyOfRoom)
    #expect(MonitorWidgetStatus(kind: .disk, percent: 85) == .gettingFull)
    #expect(MonitorWidgetStatus(kind: .disk, percent: 95) == .almostFull)
  }

  @Test("the battery says charging while it charges, else how much is left")
  func battery() {
    #expect(MonitorWidgetStatus(kind: .battery, percent: 100) == .good)
    #expect(MonitorWidgetStatus(kind: .battery, percent: 20, isCharging: true) == .charging)
    #expect(MonitorWidgetStatus(kind: .battery, percent: 20) == .gettingLow)
    #expect(MonitorWidgetStatus(kind: .battery, percent: 10) == .low)
    #expect(MonitorWidgetStatus(kind: .network, percent: 10) == nil)
  }

  @Test("CPU, memory and network open Activity on a click; disk and battery do not")
  func activity() {
    #expect(MonitorWidgetKind.cpu.opensActivity)
    #expect(MonitorWidgetKind.memory.opensActivity)
    #expect(MonitorWidgetKind.network.opensActivity)
    #expect(!MonitorWidgetKind.disk.opensActivity)
    #expect(!MonitorWidgetKind.battery.opensActivity)
  }

  @Test("the processor's temperature: cool, warm, hot, very hot; the gauge follows")
  func temperature() {
    #expect(MonitorWidgetStatus(kind: .temperature, percent: 42) == .cool)
    #expect(MonitorWidgetStatus(kind: .temperature, percent: 55) == .warm)
    #expect(MonitorWidgetStatus(kind: .temperature, percent: 78) == .hot)
    #expect(MonitorWidgetStatus(kind: .temperature, percent: 95) == .veryHot)
    #expect(GaugeLevel(celsius: 60) == .normal)
    #expect(GaugeLevel(celsius: 75) == .warning)
    #expect(GaugeLevel(celsius: 91) == .critical)
    #expect(!MonitorWidgetKind.temperature.opensActivity)
  }

  @Test("the battery's and the disk's temperatures under the processor's")
  func otherTemperatures() {
    #expect(
      MonitorFormat.otherTemperatures(TemperatureReading(cpu: 50, battery: 31.2, storage: 37.6))
        == "Batt. 31° · SSD 38°")
    #expect(MonitorFormat.otherTemperatures(TemperatureReading(cpu: 50)) == nil)
    #expect(MonitorFormat.otherTemperatures(nil) == nil)
  }
}
