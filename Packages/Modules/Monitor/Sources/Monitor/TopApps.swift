// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Darwin

/// An app (or a lone process) and its share of the processor since the previous read;
/// 100% is one core, as in Activity Monitor.
struct AppUsage: Identifiable, Equatable, Sendable {
  /// The app bundle's path, or the executable's for a process outside any app.
  let id: String
  let name: String
  let isApp: Bool
  let cpuPercent: Double
}

/// The group a process belongs to: its app, or the executable itself.
struct ProcessIdentity: Equatable, Sendable {
  /// The app bundle's path, or the executable's.
  let key: String
  let name: String
  let isApp: Bool
}

/// One process as read by `TopAppsReader`. `start` tells a reused pid from the old one.
struct ProcessSample: Equatable, Sendable {
  let pid: pid_t
  let start: UInt64
  /// CPU time, user plus system, in mach time units.
  let cpuTime: UInt64
  let identity: ProcessIdentity
}

/// The busiest apps for Monitor's panel (DESIGN.md §2.3): CPU time from `proc_pid_rusage`,
/// helpers grouped under the outermost `.app` of their path (Chrome's helpers count as
/// Chrome). It reads only while the popover or the panel tab is open and is released when
/// they close. Processes of other users (root daemons, WindowServer) need a privileged
/// helper to be read, so they are left out.
final class TopAppsReader {
  private var previous: [pid_t: ProcessSample] = [:]
  private var previousAt: ContinuousClock.Instant?
  private var lastResult: [AppUsage]?
  private let timebase: (numer: UInt32, denom: UInt32)

  init() {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    timebase = info.denom == 0 ? (1, 1) : (info.numer, info.denom)
  }

  /// The busiest apps since the previous call; `nil` on the first call (no baseline yet).
  /// Calls closer than a quarter of a second return the last result: too short to measure.
  func read(limit: Int = 5) -> [AppUsage]? {
    let now = ContinuousClock.now
    if let previousAt, now - previousAt < .milliseconds(250) { return lastResult }
    let current = sampleAll()
    defer {
      previous = Dictionary(current.map { ($0.pid, $0) }, uniquingKeysWith: { $1 })
      previousAt = now
    }
    guard let previousAt else { return nil }
    let elapsed = (now - previousAt) / .nanoseconds(1)
    lastResult = Self.top(
      previous: previous, current: current, elapsedNanoseconds: elapsed, timebase: timebase, limit: limit)
    return lastResult
  }

  /// The path is read once per process (a new pid, or a reused one with a new start time).
  private func sampleAll() -> [ProcessSample] {
    var current: [ProcessSample] = []
    for pid in Self.allPIDs() where pid > 0 {
      guard let usage = Self.rusage(pid) else { continue }
      let start = usage.ri_proc_start_abstime
      let cpuTime = usage.ri_user_time &+ usage.ri_system_time
      let known = previous[pid].flatMap { $0.start == start ? $0.identity : nil }
      guard let identity = known ?? Self.identity(of: pid) else { continue }
      current.append(ProcessSample(pid: pid, start: start, cpuTime: cpuTime, identity: identity))
    }
    return current
  }

  /// Pure part: the CPU used by each group between two reads. New pids and reused pids
  /// have no baseline and count from the next read; below half a percent is left out.
  static func top(
    previous: [pid_t: ProcessSample], current: [ProcessSample], elapsedNanoseconds: Double,
    timebase: (numer: UInt32, denom: UInt32), limit: Int
  ) -> [AppUsage] {
    guard elapsedNanoseconds > 0 else { return [] }
    let scale = Double(timebase.numer) / Double(timebase.denom)
    var nanoseconds: [String: Double] = [:]
    var identities: [String: ProcessIdentity] = [:]
    for sample in current {
      guard let old = previous[sample.pid], old.start == sample.start, sample.cpuTime >= old.cpuTime else { continue }
      let key = sample.identity.key
      nanoseconds[key, default: 0] += Double(sample.cpuTime - old.cpuTime) * scale
      identities[key] = sample.identity
    }
    var apps: [AppUsage] = []
    for (key, used) in nanoseconds {
      guard let identity = identities[key] else { continue }
      let percent = used / elapsedNanoseconds * 100
      guard percent >= 0.5 else { continue }
      apps.append(AppUsage(id: key, name: identity.name, isApp: identity.isApp, cpuPercent: percent))
    }
    apps.sort { lhs, rhs in
      lhs.cpuPercent == rhs.cpuPercent ? lhs.name < rhs.name : lhs.cpuPercent > rhs.cpuPercent
    }
    return Array(apps.prefix(limit))
  }

  /// The group a path belongs to: the outermost `.app`, or the executable itself.
  static func identity(forPath path: String) -> ProcessIdentity {
    if let range = path.range(of: ".app/") {
      let bundle = String(path[..<range.lowerBound]) + ".app"
      var name = FileManager.default.displayName(atPath: bundle)
      if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
      return ProcessIdentity(key: bundle, name: name, isApp: true)
    }
    return ProcessIdentity(key: path, name: (path as NSString).lastPathComponent, isApp: false)
  }

  /// The executable's path, from `proc_pidpath`.
  static func path(of pid: pid_t) -> String? {
    var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
    guard length > 0 else { return nil }
    return String(bytes: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, encoding: .utf8)
  }

  private static func identity(of pid: pid_t) -> ProcessIdentity? {
    path(of: pid).map(identity(forPath:))
  }

  private static func rusage(_ pid: pid_t) -> rusage_info_v2? {
    var info = rusage_info_v2()
    let result = withUnsafeMutablePointer(to: &info) { pointer in
      pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
    }
    return result == 0 ? info : nil
  }

  private static func allPIDs() -> [pid_t] {
    let estimate = proc_listallpids(nil, 0)
    guard estimate > 0 else { return [] }
    var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
    let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
    return Array(pids.prefix(Int(max(count, 0))))
  }
}
