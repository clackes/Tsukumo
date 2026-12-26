// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The readings that take longer than a frame: the sensors (about 20 ms on an M4), the
/// processes (60 ms the first time) and the devices in the registry (15 to 40 ms). On the
/// main thread they stopped every animation of the app, and an island with Monitor's
/// widgets stood still for 100 to 160 ms as it opened (measured on 26 Dec 2026).
actor SlowReaders {
  private var sensors: TemperatureReader?
  private var processes: TopAppsReader?

  /// The HID client is created at the first read and kept until `releaseSensors`.
  func temperature() -> TemperatureReading? {
    if sensors == nil { sensors = TemperatureReader() }
    return sensors?.read()
  }

  func topApps() -> [AppUsage]? {
    let reader = processes ?? TopAppsReader()
    processes = reader
    return reader.read()
  }

  func releaseSensors() { sensors = nil }
  func releaseProcesses() { processes = nil }

  func registryDevices() -> [DeviceBattery] { DeviceBatteryReader.registryDevices() }

  /// The permission too comes from another process (40 ms and more).
  func bluetoothAccess() -> (allowed: Bool, denied: Bool) {
    (DeviceBatteryReader.bluetoothAllowed, DeviceBatteryReader.bluetoothDenied)
  }
}
