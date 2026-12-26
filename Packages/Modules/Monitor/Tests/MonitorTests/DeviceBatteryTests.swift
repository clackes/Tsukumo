// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Testing

@testable import Monitor

@Suite("Device batteries")
struct DeviceBatteryTests {
  @Test("the kind comes from the name, or from the audio class")
  func kinds() {
    #expect(DeviceBattery.kind(name: "Magic Keyboard with Touch ID") == .keyboard)
    #expect(DeviceBattery.kind(name: "Magic Mouse") == .mouse)
    #expect(DeviceBattery.kind(name: "Magic Trackpad") == .trackpad)
    #expect(DeviceBattery.kind(name: "AirPods Pro di Marco") == .headphones)
    #expect(DeviceBattery.kind(name: "WH-1000XM5", majorClass: 0x04) == .headphones)
    #expect(DeviceBattery.kind(name: "UE BOOM 2") == .other)
  }

  @Test("unknown levels are dropped; left and right replace the single value")
  func levels() {
    #expect(DeviceBattery.levels(from: [.single: 0]).isEmpty)
    let pods = DeviceBattery.levels(from: [.single: 70, .left: 80, .right: 70, .case: 0])
    #expect(pods == [.left: 80, .right: 70])
  }

  @Test("summary and lowest level")
  func summary() {
    let pods = DeviceBattery(id: "a", name: "AirPods", kind: .headphones, levels: [.left: 80, .right: 75, .case: 60])
    #expect(pods.summary == "L 80 · R 75 · Case 60")
    #expect(pods.lowest == 60)
    let mouse = DeviceBattery(id: "b", name: "Mouse", kind: .mouse, levels: [.single: 42])
    #expect(mouse.summary == "42%")
  }

  @Test("rings: the Mac first, AirPods as their lower bud and their case")
  func rings() {
    let pods = DeviceBattery(id: "a", name: "AirPods", kind: .headphones, levels: [.left: 80, .right: 75, .case: 60])
    let mouse = DeviceBattery(id: "b", name: "Mouse", kind: .mouse, levels: [.single: 42])
    let rings = BatteryRing.rings(
      mac: BatteryReading(percentage: 37, state: .charging), devices: [pods, mouse])
    #expect(rings.map(\.id) == ["mac", "a", "a.case", "b"])
    #expect(rings.map(\.level) == [37, 75, 60, 42])
    #expect(rings.map(\.charging) == [true, false, false, false])
    #expect(BatteryRing.rings(mac: nil, devices: []).isEmpty)
    let caseOnly = DeviceBattery(id: "c", name: "AirPods", kind: .headphones, levels: [.case: 50])
    #expect(BatteryRing.rings(mac: nil, devices: [caseOnly]).map(\.id) == ["c.case"])
  }
}
