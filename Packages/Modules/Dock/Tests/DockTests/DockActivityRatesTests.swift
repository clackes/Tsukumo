// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import Testing

@testable import Dock

/// DockFix's Network and Disk Activity icons for Activity Monitor.
@Suite("Activity Monitor's network and disk icons")
@MainActor
struct DockActivityRatesTests {
  @Test("bytes per second each way; a counter that went back reads as nothing")
  func rates() throws {
    let old = ActivityBytes(incoming: 1000, outgoing: 500)
    let rate = try #require(
      ActivityCounters.rates(from: old, to: ActivityBytes(incoming: 3000, outgoing: 900), seconds: 2))
    #expect(rate.0 == 1000)
    #expect(rate.1 == 200)
    let reset = try #require(
      ActivityCounters.rates(from: old, to: ActivityBytes(incoming: 10, outgoing: 900), seconds: 2))
    #expect(reset.0 == 0)
    #expect(ActivityCounters.rates(from: old, to: old, seconds: 0) == nil)
  }

  @Test("only interfaces in both readings count")
  func interfaces() throws {
    let old = ["en0": ActivityBytes(incoming: 0, outgoing: 0)]
    let new = [
      "en0": ActivityBytes(incoming: 400, outgoing: 100), "en5": ActivityBytes(incoming: 9_000_000, outgoing: 0),
    ]
    let rate = try #require(ActivityCounters.rates(from: old, to: new, seconds: 1))
    #expect(rate.0 == 400)
    #expect(rate.1 == 100)
    #expect(ActivityCounters.rates(from: old, to: [:], seconds: 1) == nil)
  }

  @Test("the last twenty rates, scaled to the largest, never under the floor")
  func history() {
    var history = RateHistory()
    for value in 0..<25 { history.add(incoming: Double(value), outgoing: -1) }
    #expect(history.incoming.count == ActivityHistory.length)
    #expect(history.outgoing.allSatisfy { $0 == 0 })
    #expect(history.peak(floor: 10) == 24)
    #expect(history.peak(floor: 100) == 100)
  }

  @Test("this Mac answers")
  func counters() {
    #expect(!ActivityCounters.network().isEmpty)
    #expect(ActivityCounters.disks() != nil)
  }

  @Test("in above the line in blue, out below it in red, the newest on the right")
  func picture() throws {
    var rates = RateHistory()
    rates.add(incoming: 4_000_000, outgoing: 4_000_000)
    let image = try #require(
      ActivityIconArt.image(kind: .disk, history: ActivityHistory(), memory: 0, rates: rates, pixels: 128))
    let rep = NSBitmapImageRep(cgImage: image)
    let above = try #require(rep.colorAt(x: 99, y: 50)?.usingColorSpace(.sRGB))
    let below = try #require(rep.colorAt(x: 99, y: 78)?.usingColorSpace(.sRGB))
    #expect(above.blueComponent > 0.8 && above.redComponent < 0.5)
    #expect(below.redComponent > 0.8 && below.blueComponent < 0.5)
  }

  @Test("the sampler reads only the chosen counters, and starts again on a change")
  func sampler() {
    let sampler = ActivityIconSampler()
    sampler.kind = .network
    sampler.start {}
    sampler.sample()
    #expect(sampler.rates.incoming.count == 1)
    sampler.kind = .disk
    #expect(sampler.rates.incoming.isEmpty)
    sampler.stop()
  }
}
