// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import IOKit
import Observation

/// Bytes read from and written to the disks since startup, summed over IOKit's block
/// storage drivers' statistics (public, no permission).
struct DiskCounters: Equatable, Sendable {
  var read: UInt64
  var written: UInt64

  /// The drivers' `Statistics` dictionaries summed; nil when none has the counts.
  init?(statistics: [[String: Any]]) {
    let counted = statistics.filter { $0["Bytes (Read)"] != nil || $0["Bytes (Write)"] != nil }
    guard !counted.isEmpty else { return nil }
    func number(_ value: Any?) -> UInt64 { (value as? NSNumber)?.uint64Value ?? 0 }
    read = counted.reduce(0) { $0 &+ number($1["Bytes (Read)"]) }
    written = counted.reduce(0) { $0 &+ number($1["Bytes (Write)"]) }
  }

  init(read: UInt64, written: UInt64) {
    self.read = read
    self.written = written
  }

  /// One pass over the `IOBlockStorageDriver` services.
  static func read() -> DiskCounters? {
    var iterator: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator)
        == KERN_SUCCESS
    else { return nil }
    defer { IOObjectRelease(iterator) }
    var statistics: [[String: Any]] = []
    while case let service = IOIteratorNext(iterator), service != 0 {
      defer { IOObjectRelease(service) }
      let property = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)
      if let dictionary = property?.takeRetainedValue() as? [String: Any] { statistics.append(dictionary) }
    }
    return DiskCounters(statistics: statistics)
  }
}

/// Disk activity for its widget (DockFix's Activity tile has a disk metric): read and
/// written bytes per second. The drivers are read only while such a widget shows
/// (`watch`), at the Monitor's sampling pace.
@MainActor
@Observable
final class DiskActivityModel {
  private(set) var readPerSecond: Double?
  private(set) var writtenPerSecond: Double?
  @ObservationIgnored private var viewers = 0
  @ObservationIgnored private var previous: (at: ContinuousClock.Instant, counters: DiskCounters)?

  var isWatched: Bool { viewers > 0 }

  func watch(_ visible: Bool) {
    viewers = max(0, viewers + (visible ? 1 : -1))
    if viewers == 0 { reset() }
  }

  /// At each Monitor sample, while watched.
  func sample(at now: ContinuousClock.Instant = .now) {
    guard isWatched, let counters = DiskCounters.read() else { return }
    update(counters, at: now)
  }

  /// Rates from the previous counters; none across a gap longer than the Monitor's
  /// longest interval, nor when a counter went back (a disk was ejected).
  func update(_ counters: DiskCounters, at now: ContinuousClock.Instant) {
    defer { previous = (now, counters) }
    guard let previous else { return }
    let elapsed = now - previous.at
    let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    guard seconds > 0, seconds <= MonitorModel.longestInterval, counters.read >= previous.counters.read,
      counters.written >= previous.counters.written
    else {
      readPerSecond = nil
      writtenPerSecond = nil
      return
    }
    readPerSecond = Double(counters.read - previous.counters.read) / seconds
    writtenPerSecond = Double(counters.written - previous.counters.written) / seconds
  }

  private func reset() {
    previous = nil
    readPerSecond = nil
    writtenPerSecond = nil
  }
}
