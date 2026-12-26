// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Monitor

@MainActor
@Suite("Monitor: menu bar readouts")
struct MenuBarReadoutsTests {
  private static let figure = "\u{2007}"

  private func model(battery: BatteryReading? = nil) -> MonitorModel {
    let model = MonitorModel()
    let start = ContinuousClock.now
    let interfaces = ["en0": NetworkCounters(received: 0, sent: 0)]
    model.update(
      SystemMetricsSample(
        timestamp: start, cpuTicks: [100, 50, 800, 0], memoryUsedBytes: 6, memoryTotalBytes: 8,
        network: interfaces, diskUsedBytes: 1, diskTotalBytes: 2, battery: battery))
    model.update(
      SystemMetricsSample(
        timestamp: start + .seconds(1), cpuTicks: [130, 60, 860, 0], memoryUsedBytes: 6, memoryTotalBytes: 8,
        network: ["en0": NetworkCounters(received: 1_200_000, sent: 30_000)], diskUsedBytes: 1, diskTotalBytes: 2,
        battery: battery))
    return model
  }

  @Test("the processor alone by default; the chosen values in order; nothing chosen = icon only")
  func titles() {
    let model = model(battery: BatteryReading(percentage: 80, state: .discharging))
    #expect(model.statusTitle(MenuBarReadouts()) == model.cpuStatus)
    var all = MenuBarReadouts()
    all.memory = true
    all.network = true
    all.battery = true
    let title = model.statusTitle(all) ?? ""
    #expect(title.hasPrefix(model.cpuStatus))
    #expect(title.contains("RAM 75%"))
    #expect(title.contains("↓1.2M ↑\(Self.figure)30K"))
    #expect(title.hasSuffix("BAT 80%"))
    let spoken = model.accessibilitySummary(all)
    #expect(spoken.contains("network down 1.2M, up 30K"))
    #expect(!spoken.contains(Self.figure) && !spoken.contains("↓"))
    var none = MenuBarReadouts()
    none.cpu = false
    #expect(model.statusTitle(none) == nil)
    #expect(model.accessibilitySummary(none) == "Monitor")
  }

  @Test("no battery: the battery readout is left out instead of showing a dash")
  func noBattery() {
    var readouts = MenuBarReadouts()
    readouts.cpu = false
    readouts.battery = true
    #expect(model().statusTitle(readouts) == nil)
  }

  @Test("GPU after the processor; a dash until the first read")
  func gpuReadout() {
    let model = model()
    var readouts = MenuBarReadouts()
    readouts.gpu = true
    readouts.memory = true
    #expect(model.statusTitle(readouts) == "\(model.cpuStatus)  GPU —  RAM 75%")
    model.power = PowerReading(gpuPercent: 58.6)
    #expect(model.statusTitle(readouts) == "\(model.cpuStatus)  GPU 59%  RAM 75%")
    #expect(model.accessibilitySummary(readouts).contains("GPU 59%"))
  }

  @Test("the network readout is always four characters wide")
  func compactRate() {
    let cases: [(Double, String)] = [
      (0, "\(Self.figure)\(Self.figure)0K"), (499, "\(Self.figure)\(Self.figure)0K"),
      (830_000, "830K"), (999_400, "999K"), (999_600, "1.0M"), (1_240_000, "1.2M"),
      (45_000_000, "\(Self.figure)45M"), (-5, "\(Self.figure)\(Self.figure)0K"),
      (.nan, "\(Self.figure)\(Self.figure)0K"),
    ]
    for (rate, expected) in cases {
      #expect(MonitorFormat.compactRate(rate) == expected, "rate \(rate)")
      #expect(MonitorFormat.compactRate(rate).count == 4)
    }
  }

  @Test("saved choice: missing keys take the defaults")
  func decoding() throws {
    let empty = try JSONDecoder().decode(MenuBarReadouts.self, from: Data("{}".utf8))
    #expect(empty == MenuBarReadouts())
    let some = try JSONDecoder().decode(MenuBarReadouts.self, from: Data(#"{"cpu":false,"network":true}"#.utf8))
    #expect(!some.cpu && some.network && !some.memory && !some.gpu)
  }

  @Test("the choice reports changes once, and not when set to the same value")
  func choice() {
    let choice = ReadoutChoice()
    var saved: [MenuBarReadouts] = []
    choice.onChange = { saved.append($0) }
    choice.readouts.memory = true
    choice.readouts.memory = true
    #expect(saved.count == 1)
  }
}
