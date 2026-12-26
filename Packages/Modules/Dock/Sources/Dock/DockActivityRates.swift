// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Darwin
import Foundation
import IOKit

/// Bytes moved since startup, one way and the other: received and sent, or read and
/// written.
struct ActivityBytes: Equatable, Sendable {
  var incoming: UInt64
  var outgoing: UInt64
}

/// The network's and the disks' counters, read by the Dock for Activity Monitor's icon
/// only: the Monitor module reads its own, which the Dock may not (DESIGN.md §4.3).
/// Public interfaces, no permission.
enum ActivityCounters {
  /// Per physical interface (`en*`, `pdp_ip*`, so VPN and bridge traffic is not counted
  /// twice), from the 64-bit counters of `NET_RT_IFLIST2` (`getifaddrs`' wrap at 4 GB).
  static func network() -> [String: ActivityBytes] {
    var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
    // The table may grow between measuring and reading (ENOMEM): once more, with room.
    for _ in 0..<3 {
      var length = 0
      guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return [:] }
      length += length / 4 + 1024
      var buffer = [UInt8](repeating: 0, count: length)
      if sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0 {
        return interfaces(in: buffer, length: length)
      }
      guard errno == ENOMEM else { return [:] }
    }
    return [:]
  }

  private static func interfaces(in buffer: [UInt8], length: Int) -> [String: ActivityBytes] {
    var result: [String: ActivityBytes] = [:]
    buffer.withUnsafeBytes { raw in
      var offset = 0
      while offset + MemoryLayout<if_msghdr>.size <= length {
        let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
        let size = Int(header.ifm_msglen)
        guard size > 0 else { break }
        defer { offset += size }
        guard Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length else { continue }
        let info = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        guard if_indextoname(UInt32(info.ifm_index), &name) != nil else { continue }
        let bytes = name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        guard let interface = String(bytes: bytes, encoding: .utf8),
          interface.hasPrefix("en") || interface.hasPrefix("pdp_ip")
        else { continue }
        result[interface] = ActivityBytes(incoming: info.ifm_data.ifi_ibytes, outgoing: info.ifm_data.ifi_obytes)
      }
    }
    return result
  }

  /// Read and written bytes, summed over IOKit's block storage drivers; nil when none
  /// counts them.
  static func disks() -> ActivityBytes? {
    var iterator: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator)
        == KERN_SUCCESS
    else { return nil }
    defer { IOObjectRelease(iterator) }
    var total: ActivityBytes?
    while case let service = IOIteratorNext(iterator), service != 0 {
      defer { IOObjectRelease(service) }
      let property = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)
      guard let statistics = property?.takeRetainedValue() as? [String: Any],
        let read = statistics["Bytes (Read)"] as? NSNumber, let written = statistics["Bytes (Write)"] as? NSNumber
      else { continue }
      var sum = total ?? ActivityBytes(incoming: 0, outgoing: 0)
      sum.incoming &+= read.uint64Value
      sum.outgoing &+= written.uint64Value
      total = sum
    }
    return total
  }

  /// Bytes per second each way between two readings `seconds` apart; a counter that
  /// went back (a driver or interface reset) reads as nothing.
  static func rates(from old: ActivityBytes, to new: ActivityBytes, seconds: Double) -> (Double, Double)? {
    guard seconds > 0 else { return nil }
    let incoming = new.incoming >= old.incoming ? Double(new.incoming - old.incoming) : 0
    let outgoing = new.outgoing >= old.outgoing ? Double(new.outgoing - old.outgoing) : 0
    return (incoming / seconds, outgoing / seconds)
  }

  /// The same over the interfaces in both readings only, so one that comes or goes
  /// does not read as a burst.
  static func rates(from old: [String: ActivityBytes], to new: [String: ActivityBytes], seconds: Double) -> (
    Double, Double
  )? {
    guard seconds > 0, !new.isEmpty else { return nil }
    var incoming = 0.0
    var outgoing = 0.0
    for (name, now) in new {
      guard let before = old[name], let rate = rates(from: before, to: now, seconds: seconds) else { continue }
      incoming += rate.0
      outgoing += rate.1
    }
    return (incoming, outgoing)
  }
}

/// The last rates each way, newest last.
struct RateHistory: Equatable {
  private(set) var incoming: [Double] = []
  private(set) var outgoing: [Double] = []

  mutating func add(incoming new: Double, outgoing out: Double) {
    incoming.append(max(new, 0))
    outgoing.append(max(out, 0))
    let extra = incoming.count - ActivityHistory.length
    if extra > 0 {
      incoming.removeFirst(extra)
      outgoing.removeFirst(extra)
    }
  }

  /// The scale: the largest rate either way, never under `floor`, so a quiet link or
  /// disk stays low instead of filling the icon.
  func peak(floor: Double) -> Double {
    max(floor, incoming.max() ?? 0, outgoing.max() ?? 0)
  }
}

extension ActivityIconArt {
  static let blue = CGColor(srgbRed: 0.27, green: 0.56, blue: 1, alpha: 1)
  /// Below these the graph is scaled as if they were the peak: 32 KB/s on the network,
  /// 1 MB/s on the disks.
  static let networkFloor = 32.0 * 1024
  static let diskFloor = 1024.0 * 1024

  /// In (received, read) above the middle line in blue, out (sent, written) below it in
  /// red, as Activity Monitor's Network and Disk graphs; the newest on the right.
  static func drawRates(_ history: RateHistory, floor: Double, in rect: CGRect, context: CGContext) {
    let count = ActivityHistory.length
    let pitch = rect.width / CGFloat(count)
    let half = rect.height / 2
    let middle = rect.midY
    context.setFillColor(CGColor(gray: 1, alpha: 0.18))
    context.fill(CGRect(x: rect.minX, y: middle - 0.5, width: rect.width, height: 1))
    let peak = history.peak(floor: floor)
    let first = count - history.incoming.count
    for (index, (incoming, outgoing)) in zip(history.incoming, history.outgoing).enumerated() {
      let left = rect.minX + CGFloat(first + index) * pitch
      if incoming > 0 {
        context.setFillColor(blue)
        context.fill(CGRect(x: left, y: middle, width: pitch * 0.72, height: max(half * CGFloat(incoming / peak), 1)))
      }
      if outgoing > 0 {
        let height = max(half * CGFloat(outgoing / peak), 1)
        context.setFillColor(red)
        context.fill(CGRect(x: left, y: middle - height, width: pitch * 0.72, height: height))
      }
    }
  }
}
