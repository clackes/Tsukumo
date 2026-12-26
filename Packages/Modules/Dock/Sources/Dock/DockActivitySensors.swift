// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import IOKit

extension SystemLoad {
  /// The graphics processor's busy share, from the statistics its driver publishes in
  /// IOKit; the busiest when there are several, nil when none says. Public, no permission.
  static func gpuBusy() -> Double? {
    var iterator: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS
    else { return nil }
    defer { IOObjectRelease(iterator) }
    var busiest: Double?
    while case let service = IOIteratorNext(iterator), service != 0 {
      defer { IOObjectRelease(service) }
      let property = IORegistryEntryCreateCFProperty(
        service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)
      guard let statistics = property?.takeRetainedValue() as? [String: Any],
        let busy = gpuBusy(in: statistics)
      else { continue }
      busiest = max(busiest ?? 0, busy)
    }
    return busiest
  }

  /// "Device Utilization %" as a share, 0…1.
  static func gpuBusy(in statistics: [String: Any]) -> Double? {
    guard let percent = statistics["Device Utilization %"] as? NSNumber else { return nil }
    return min(max(percent.doubleValue / 100, 0), 1)
  }
}

/// The processor's temperature, read by the Dock for Activity Monitor's icon only: the
/// method of the Monitor module's `TemperatureReader`, which the Dock may not use
/// (DESIGN.md §4.3).
///
/// IOKit's HID event client is not in the public headers: its functions are resolved
/// with `dlsym` and, if one is missing or the Mac has no sensor, there is no reader and
/// the icon shows "—". A read costs about 17 ms, hence `ActivityIconSampler`'s slower
/// pace for it.
@MainActor
final class ProcessorThermometer {
  private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
  private typealias SetMatching = @convention(c) (AnyObject, CFDictionary) -> Int32
  private typealias CopyServices = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
  private typealias CopyProperty = @convention(c) (AnyObject, CFString) -> Unmanaged<CFTypeRef>?
  private typealias CopyEvent = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
  private typealias GetFloat = @convention(c) (AnyObject, Int32) -> Double

  /// `kIOHIDEventTypeTemperature` and its value field.
  private static let temperatureType: Int64 = 15
  private static let temperatureField: Int32 = 15 << 16
  /// HID page and usage of Apple temperature sensors.
  private static let matching = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5]

  private let copyEvent: CopyEvent
  private let getFloat: GetFloat
  /// The services answer only while their client lives.
  private let client: AnyObject
  private let sensors: [AnyObject]

  init?() {
    guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else { return nil }
    func symbol<Function>(_ name: String, as type: Function.Type) -> Function? {
      dlsym(handle, name).map { unsafeBitCast($0, to: type) }
    }
    guard
      let create = symbol("IOHIDEventSystemClientCreate", as: Create.self),
      let setMatching = symbol("IOHIDEventSystemClientSetMatching", as: SetMatching.self),
      let copyServices = symbol("IOHIDEventSystemClientCopyServices", as: CopyServices.self),
      let copyProperty = symbol("IOHIDServiceClientCopyProperty", as: CopyProperty.self),
      let copyEvent = symbol("IOHIDServiceClientCopyEvent", as: CopyEvent.self),
      let getFloat = symbol("IOHIDEventGetFloatValue", as: GetFloat.self),
      let client = create(kCFAllocatorDefault)?.takeRetainedValue()
    else { return nil }
    _ = setMatching(client, Self.matching as CFDictionary)
    let services = copyServices(client)?.takeRetainedValue() as? [AnyObject] ?? []
    let sensors = services.filter {
      Self.isProcessor(copyProperty($0, "Product" as CFString)?.takeRetainedValue() as? String ?? "")
    }
    guard !sensors.isEmpty else { return nil }
    self.client = client
    self.copyEvent = copyEvent
    self.getFloat = getFloat
    self.sensors = sensors
  }

  /// "tdie" are the sensors on the processor's die.
  static func isProcessor(_ name: String) -> Bool { name.contains("tdie") }

  /// The hottest sensor, in degrees Celsius; some answer out of range (−22 °C), which
  /// does not count.
  static func hottest(_ values: [Double]) -> Double? {
    values.filter { $0 > 0 && $0 < 130 }.max()
  }

  func read() -> Double? {
    Self.hottest(
      sensors.compactMap { sensor in
        guard let event = copyEvent(sensor, Self.temperatureType, 0, 0)?.takeRetainedValue() else { return nil }
        return getFloat(event, Self.temperatureField)
      })
  }
}

extension ActivityIconArt {
  /// The gauge's filling for a temperature: 0–100 °C, so its colours change at 70 and
  /// 90 °C as the Monitor module's temperature widget; empty without a reading.
  static func gaugeShare(celsius: Double?) -> Double {
    min(max((celsius ?? 0) / 100, 0), 1)
  }

  /// "52°" in the user's unit; "—" without a reading.
  static func degrees(_ celsius: Double?, locale: Locale = .autoupdatingCurrent) -> String {
    guard let celsius else { return "—" }
    let format = Measurement<UnitTemperature>.FormatStyle(
      width: .narrow, locale: locale, usage: .general, hidesScaleName: true,
      numberFormatStyle: .number.precision(.fractionLength(0)))
    return Measurement(value: celsius, unit: UnitTemperature.celsius).formatted(format)
  }
}
