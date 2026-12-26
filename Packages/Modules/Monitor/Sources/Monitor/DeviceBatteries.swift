// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreBluetooth
import Foundation
import IOBluetooth
import IOKit
import ModuleKit
import Observation

/// A wireless device and its batteries (DESIGN.md §2.3.1).
struct DeviceBattery: Identifiable, Equatable, Sendable {
  enum Kind: Equatable, Sendable {
    case headphones, keyboard, mouse, trackpad, other

    var symbol: String {
      switch self {
      case .headphones: "airpods"
      case .keyboard: "keyboard"
      case .mouse: "computermouse"
      case .trackpad: "rectangle.and.hand.point.up.left"
      case .other: "dot.radiowaves.left.and.right"
      }
    }
  }

  /// One battery of the device: AirPods have three.
  enum Part: String, CaseIterable, Sendable {
    case single, left, right, `case`
  }

  let id: String
  let name: String
  let kind: Kind
  /// Percentages 1–100; a part that reports nothing is missing.
  let levels: [Part: Int]

  /// The lowest level: what the user needs to know first.
  var lowest: Int? { levels.values.min() }

  /// "L 80 · R 75 · Case 60", or "80%" for one battery.
  var summary: String {
    if levels.count == 1, let level = levels.values.first { return "\(level)%" }
    let names: [Part: String] = [.left: "L", .right: "R", .case: String(localized: "Case"), .single: ""]
    return Part.allCases.compactMap { part in levels[part].map { "\(names[part] ?? "") \($0)" } }
      .joined(separator: " · ")
  }

  /// From the device's name when the class says nothing more precise.
  static func kind(name: String, majorClass: UInt32 = 0) -> Kind {
    let lower = name.lowercased()
    if lower.contains("trackpad") { return .trackpad }
    if lower.contains("mouse") { return .mouse }
    if lower.contains("keyboard") { return .keyboard }
    if majorClass == 0x04 || ["airpods", "beats", "headphones", "buds"].contains(where: lower.contains) {
      return .headphones
    }
    return .other
  }

  /// Battery levels as IOBluetooth reports them: 0 means "not known".
  static func levels(from raw: [Part: Int]) -> [Part: Int] {
    var levels = raw.filter { (1...100).contains($0.value) }
    // AirPods also report a single value equal to the lower bud: left/right say more.
    if levels[.left] != nil || levels[.right] != nil { levels[.single] = nil }
    return levels
  }
}

/// A ring of the Devices widget (Swivora's Overview, DESIGN.md §2.1.8): the Mac or one
/// battery of a device.
struct BatteryRing: Identifiable, Equatable, Sendable {
  let id: String
  let name: String
  let symbol: String
  let level: Int
  let charging: Bool

  /// The Mac first, then each device; AirPods as their buds (the lower one) and their case.
  static func rings(mac: BatteryReading?, devices: [DeviceBattery]) -> [BatteryRing] {
    var rings: [BatteryRing] = []
    if let mac {
      rings.append(
        BatteryRing(
          id: "mac", name: String(localized: "Mac"), symbol: "laptopcomputer", level: mac.percentage,
          charging: mac.state == .charging))
    }
    for device in devices {
      if let level = [device.levels[.single], device.levels[.left], device.levels[.right]].compactMap(\.self).min() {
        rings.append(
          BatteryRing(id: device.id, name: device.name, symbol: device.kind.symbol, level: level, charging: false))
      }
      if let level = device.levels[.case] {
        rings.append(
          BatteryRing(
            id: device.id + ".case", name: device.name + " · " + String(localized: "Case"),
            symbol: "airpods.chargingcase", level: level, charging: false))
      }
    }
    return rings
  }
}

/// Reads batteries of connected devices. Apple keyboards, mice and trackpads are in the
/// I/O Registry (no permission); AirPods and other headphones come from IOBluetooth,
/// which needs the Bluetooth permission (asked by macOS the first time).
enum DeviceBatteryReader {
  /// The registry's devices, read off the main thread, with IOBluetooth's, which answers
  /// only there.
  @MainActor
  static func merged(with registry: [DeviceBattery]) -> [DeviceBattery] {
    var devices = registry
    let known = Set(devices.map { $0.name.lowercased() })
    devices += bluetoothDevices().filter { !known.contains($0.name.lowercased()) }
    return devices.sorted { ($0.kind == .headphones ? 0 : 1, $0.name) < ($1.kind == .headphones ? 0 : 1, $1.name) }
  }

  /// `true` once the user has answered macOS's Bluetooth prompt with Allow.
  static var bluetoothAllowed: Bool { CBManager.authorization == .allowedAlways }
  static var bluetoothDenied: Bool { [.denied, .restricted].contains(CBManager.authorization) }

  static func registryDevices() -> [DeviceBattery] {
    var iterator: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(
        kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &iterator) == KERN_SUCCESS
    else { return [] }
    defer { IOObjectRelease(iterator) }
    var devices: [DeviceBattery] = []
    while case let service = IOIteratorNext(iterator), service != 0 {
      defer { IOObjectRelease(service) }
      guard let percent = property(service, "BatteryPercent") as? Int,
        let name = property(service, "Product") as? String
      else { continue }
      let address = property(service, "DeviceAddress") as? String ?? name
      let levels = DeviceBattery.levels(from: [.single: percent])
      guard !levels.isEmpty else { continue }
      devices.append(DeviceBattery(id: address, name: name, kind: DeviceBattery.kind(name: name), levels: levels))
    }
    return devices
  }

  private static func property(_ service: io_object_t, _ key: String) -> Any? {
    IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
  }

  /// Private but long-standing properties of `IOBluetoothDevice` (the ones the Bluetooth
  /// menu shows); checked one by one, so a macOS without them simply shows no levels.
  private static let keys: [(DeviceBattery.Part, String)] = [
    (.single, "batteryPercentSingle"), (.left, "batteryPercentLeft"), (.right, "batteryPercentRight"),
    (.case, "batteryPercentCase"),
  ]

  @MainActor
  private static func bluetoothDevices() -> [DeviceBattery] {
    // Never before the user has allowed it: the call itself would show the prompt.
    guard bluetoothAllowed, let paired = IOBluetoothDevice.pairedDevices() else { return [] }
    return paired.compactMap { item -> DeviceBattery? in
      guard let device = item as? IOBluetoothDevice, device.isConnected(), let name = device.name else { return nil }
      var raw: [DeviceBattery.Part: Int] = [:]
      for (part, key) in keys where device.responds(to: NSSelectorFromString(key)) {
        raw[part] = (device.value(forKey: key) as? NSNumber)?.intValue
      }
      let levels = DeviceBattery.levels(from: raw)
      guard !levels.isEmpty else { return nil }
      return DeviceBattery(
        id: device.addressString ?? name, name: name,
        kind: DeviceBattery.kind(name: name, majorClass: device.deviceClassMajor), levels: levels)
    }
  }

  /// From a click: the first IOBluetooth call makes macOS ask for the permission.
  @MainActor
  static func requestBluetooth() {
    _ = IOBluetoothDevice.pairedDevices()
  }
}

/// Devices shown by the widget. It reads only while a Devices widget is on screen:
/// at once, every minute (batteries change slowly) and when a device connects.
@MainActor
@Observable
final class DeviceBatteryModel {
  private(set) var devices: [DeviceBattery] = []
  /// The Mac's own battery: the first ring.
  private(set) var mac: BatteryReading?
  private(set) var bluetoothAllowed = false
  private(set) var bluetoothDenied = false
  /// False until the first reading: nothing is said about the permission before.
  private(set) var knowsBluetoothAccess = false
  @ObservationIgnored private var viewers = 0
  @ObservationIgnored private var timer: ResourceBag.Token?
  @ObservationIgnored private var connections: IOBluetoothUserNotification?
  @ObservationIgnored private let resources: ResourceBag
  @ObservationIgnored private var target: ConnectionTarget?
  @ObservationIgnored private let slowReaders = SlowReaders()
  @ObservationIgnored private var reading: Task<Void, Never>?

  static let interval: Duration = .seconds(60)
  /// How long an island takes to come out.
  static let openingTime: Duration = .milliseconds(600)

  init(resources: ResourceBag) {
    self.resources = resources
  }

  func viewerAppeared() {
    viewers += 1
    guard viewers == 1 else { return }
    refresh()
    timer = resources.addTimer(every: Self.interval, tolerance: .seconds(10)) { [weak self] in self?.refresh() }
  }

  private func watchConnections() {
    guard bluetoothAllowed, viewers > 0, connections == nil else { return }
    let target = ConnectionTarget { [weak self] in self?.refreshSoon() }
    self.target = target
    connections = IOBluetoothDevice.register(
      forConnectNotifications: target, selector: #selector(ConnectionTarget.connected(_:device:)))
  }

  func viewerDisappeared() {
    viewers = max(0, viewers - 1)
    guard viewers == 0 else { return }
    stop()
  }

  func stop() {
    if let timer { resources.cancel(timer) }
    timer = nil
    reading?.cancel()
    reading = nil
    connections?.unregister()
    connections = nil
    target = nil
  }

  func refresh() {
    let battery = SystemMetricsReader.readBattery()
    if battery != mac { mac = battery }
    guard reading == nil else { return }
    reading = Task { [weak self, slowReaders] in
      let registry = await slowReaders.registryDevices()
      let access = await slowReaders.bluetoothAccess()
      // IOBluetooth stops the main thread for a moment: once the island is out.
      try? await Task.sleep(for: Self.openingTime)
      guard !Task.isCancelled, let self else { return }
      self.reading = nil
      self.bluetoothAllowed = access.allowed
      self.bluetoothDenied = access.denied
      self.knowsBluetoothAccess = true
      self.watchConnections()
      let current = DeviceBatteryReader.merged(with: registry)
      if current != self.devices { self.devices = current }
    }
  }

  func requestBluetooth() {
    DeviceBatteryReader.requestBluetooth()
    refreshSoon()
  }

  /// A device that just connected reports its batteries a moment later.
  private func refreshSoon() {
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(3))
      self?.refresh()
    }
  }
}

/// Target of IOBluetooth's connect notifications (Objective-C selector, main thread).
private final class ConnectionTarget: NSObject {
  private let onConnect: @MainActor @Sendable () -> Void

  init(onConnect: @escaping @MainActor @Sendable () -> Void) {
    self.onConnect = onConnect
  }

  @objc func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
    let onConnect = onConnect
    MainActor.assumeIsolated { onConnect() }
  }
}
