// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Monitor

/// Disk reads and writes per second, from the block storage drivers' statistics.
@Suite("Disk activity")
@MainActor
struct DiskActivityTests {
  @Test("the drivers' counts are summed; drivers without them are left out")
  func counters() {
    let counters = DiskCounters(statistics: [
      ["Bytes (Read)": NSNumber(value: 1000), "Bytes (Write)": NSNumber(value: 300)],
      ["Bytes (Read)": NSNumber(value: 24)],
      ["Operations (Read)": NSNumber(value: 9)],
    ])
    #expect(counters == DiskCounters(read: 1024, written: 300))
    #expect(DiskCounters(statistics: [["Latency": 1]]) == nil)
    #expect(DiskCounters(statistics: []) == nil)
  }

  @Test("this Mac's disks answer")
  func readsThisMac() {
    #expect(DiskCounters.read() != nil)
  }

  @Test("rates from one sample to the next; none across a gap or a counter going back")
  func rates() {
    let model = DiskActivityModel()
    let start = ContinuousClock.now
    model.update(DiskCounters(read: 1000, written: 0), at: start)
    #expect(model.readPerSecond == nil)
    model.update(DiskCounters(read: 3000, written: 500), at: start + .seconds(2))
    #expect(model.readPerSecond == 1000 && model.writtenPerSecond == 250)
    model.update(DiskCounters(read: 10, written: 600), at: start + .seconds(3))
    #expect(model.readPerSecond == nil && model.writtenPerSecond == nil)
    model.update(DiskCounters(read: 20, written: 700), at: start + .seconds(60))
    #expect(model.readPerSecond == nil)
  }

  @Test("watched only while a widget shows; the rates go when the last one does")
  func watching() {
    let model = DiskActivityModel()
    #expect(!model.isWatched)
    model.watch(true)
    model.watch(true)
    model.watch(false)
    #expect(model.isWatched)
    let start = ContinuousClock.now
    model.update(DiskCounters(read: 0, written: 0), at: start)
    model.update(DiskCounters(read: 100, written: 0), at: start + .seconds(1))
    model.watch(false)
    #expect(!model.isWatched && model.readPerSecond == nil)
    #expect(!MonitorWidgetKind.diskActivity.opensActivity && MonitorWidgetKind.diskActivity.showsRates)
  }
}
