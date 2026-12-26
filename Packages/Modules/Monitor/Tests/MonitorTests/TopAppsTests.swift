// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Darwin
import Foundation
import Testing

@testable import Monitor

@MainActor
@Suite("Monitor: busiest apps")
struct TopAppsTests {
  private let chrome = "/Applications/Google Chrome.app"

  private func process(_ pid: pid_t, start: UInt64 = 1, cpu: UInt64, key: String, name: String) -> ProcessSample {
    let identity = ProcessIdentity(key: key, name: name, isApp: key.hasSuffix(".app"))
    return ProcessSample(pid: pid, start: start, cpuTime: cpu, identity: identity)
  }

  @Test("helpers count under their app; the outermost .app wins")
  func identity() {
    let helper = TopAppsReader.identity(
      forPath: chrome + "/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper.app"
        + "/Contents/MacOS/Google Chrome Helper")
    #expect(helper.key == chrome)
    #expect(helper.isApp)
    let tool = TopAppsReader.identity(forPath: "/opt/homebrew/bin/node")
    #expect(tool.key == "/opt/homebrew/bin/node")
    #expect(tool.name == "node")
    #expect(!tool.isApp)
  }

  @Test("CPU between two reads, grouped, sorted, limited; new, reused and backwards pids are skipped")
  func top() {
    let second = 1e9
    let previous: [pid_t: ProcessSample] = [
      1: process(1, cpu: 0, key: chrome, name: "Chrome"),
      2: process(2, cpu: 0, key: chrome, name: "Chrome"),
      3: process(3, cpu: 0, key: "/usr/bin/a", name: "a"),
      4: process(4, start: 1, cpu: 0, key: "/usr/bin/b", name: "b"),
      5: process(5, cpu: 900_000_000, key: "/usr/bin/c", name: "c"),
      6: process(6, cpu: 0, key: "/usr/bin/idle", name: "idle"),
    ]
    let current = [
      process(1, cpu: 300_000_000, key: chrome, name: "Chrome"),
      process(2, cpu: 200_000_000, key: chrome, name: "Chrome"),
      process(3, cpu: 100_000_000, key: "/usr/bin/a", name: "a"),
      process(4, start: 2, cpu: 800_000_000, key: "/usr/bin/b", name: "b"),
      process(5, cpu: 100, key: "/usr/bin/c", name: "c"),
      process(6, cpu: 1_000_000, key: "/usr/bin/idle", name: "idle"),
      process(7, cpu: 999_000_000, key: "/usr/bin/new", name: "new"),
    ]
    let apps = TopAppsReader.top(
      previous: previous, current: current, elapsedNanoseconds: second, timebase: (1, 1), limit: 5)
    #expect(apps.map(\.name) == ["Chrome", "a"])
    #expect(apps.first?.cpuPercent == 50)
    #expect(apps.first?.isApp == true)
    let limited = TopAppsReader.top(
      previous: previous, current: current, elapsedNanoseconds: second, timebase: (1, 1), limit: 1)
    #expect(limited.count == 1)
  }

  @Test("mach time units become nanoseconds with the timebase (Apple silicon: 125/3)")
  func timebase() {
    let previous: [pid_t: ProcessSample] = [1: process(1, cpu: 0, key: "/x", name: "x")]
    let current = [process(1, cpu: 24_000_000, key: "/x", name: "x")]
    let apps = TopAppsReader.top(
      previous: previous, current: current, elapsedNanoseconds: 1e9, timebase: (125, 3), limit: 5)
    #expect(apps.first?.cpuPercent == 100)
  }

  @Test("a real read: the first call is a baseline, then this busy test process shows up")
  func liveRead() {
    let reader = TopAppsReader()
    #expect(reader.read(limit: 50) == nil)
    let end = ContinuousClock.now + .milliseconds(400)
    var spin = 0.0
    while ContinuousClock.now < end { spin += sin(spin) + 1 }
    let apps = reader.read(limit: 50) ?? []
    #expect(spin > 0)
    let me = TopAppsReader.identity(forPath: TopAppsReader.path(of: getpid()) ?? "")
    let mine = apps.first { $0.id == me.key }
    #expect(mine != nil)
    #expect((mine?.cpuPercent ?? 0) > 40)
    #expect(reader.read(limit: 50) == apps)
  }
}
