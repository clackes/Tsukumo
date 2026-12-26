// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Observation

/// What Monitor's menu bar item shows (Settings → Monitor → Menu Bar); the processor by
/// default. Every value is rounded to what is shown, so the item is redrawn only when its
/// text changes (§5.2 rule 11). Network changes the most, so it is off by default. The
/// graphics processor is read in the background only while its readout is chosen.
struct MenuBarReadouts: Codable, Equatable, Sendable {
  var cpu = true
  var gpu = false
  var memory = false
  var network = false
  var battery = false

  init() {}

  init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    cpu = try values.decodeIfPresent(Bool.self, forKey: .cpu) ?? true
    gpu = try values.decodeIfPresent(Bool.self, forKey: .gpu) ?? false
    memory = try values.decodeIfPresent(Bool.self, forKey: .memory) ?? false
    network = try values.decodeIfPresent(Bool.self, forKey: .network) ?? false
    battery = try values.decodeIfPresent(Bool.self, forKey: .battery) ?? false
  }
}

/// The choice, shared by Settings and the module; saved on every change.
@MainActor
@Observable
final class ReadoutChoice {
  var readouts = MenuBarReadouts() {
    didSet { if readouts != oldValue { onChange?(readouts) } }
  }
  @ObservationIgnored var onChange: ((MenuBarReadouts) -> Void)?
}

extension MonitorModel {
  /// The item's text; `nil` when nothing is chosen (the symbol alone).
  func statusTitle(_ readouts: MenuBarReadouts) -> String? {
    let parts = statusParts(readouts)
    return parts.isEmpty ? nil : parts.joined(separator: "  ")
  }

  /// Only what the item shows, so it changes only with the title. Arrows become words
  /// and the padding goes, so VoiceOver reads "network down 7K, up 13K".
  func accessibilitySummary(_ readouts: MenuBarReadouts = MenuBarReadouts()) -> String {
    let parts = statusParts(readouts, spoken: true)
    return parts.isEmpty ? String(localized: "Monitor") : String(localized: "Monitor, \(parts.joined(separator: ", "))")
  }

  var gpuStatus: String {
    guard let gpu = power?.gpuPercent else { return String(localized: "GPU —") }
    return String(localized: "GPU \(Int(gpu.rounded()))%")
  }

  var memoryStatus: String {
    guard let usage = MonitorFormat.usage(used: memoryUsedBytes, total: memoryTotalBytes) else {
      return String(localized: "RAM —")
    }
    return String(localized: "RAM \(Int(usage.rounded()))%")
  }

  var networkStatus: String {
    guard let received = receivedBytesPerSecond, let sent = sentBytesPerSecond else { return "↓— ↑—" }
    return "↓\(MonitorFormat.compactRate(received)) ↑\(MonitorFormat.compactRate(sent))"
  }

  private var spokenNetworkStatus: String {
    guard let received = receivedBytesPerSecond, let sent = sentBytesPerSecond else {
      return String(localized: "network unavailable")
    }
    let down = MonitorFormat.compactRate(received).replacingOccurrences(of: "\u{2007}", with: "")
    let up = MonitorFormat.compactRate(sent).replacingOccurrences(of: "\u{2007}", with: "")
    return String(localized: "network down \(down), up \(up)")
  }

  private func statusParts(_ readouts: MenuBarReadouts, spoken: Bool = false) -> [String] {
    var parts: [String] = []
    if readouts.cpu { parts.append(cpuStatus) }
    if readouts.gpu { parts.append(gpuStatus) }
    if readouts.memory { parts.append(memoryStatus) }
    if readouts.network { parts.append(spoken ? spokenNetworkStatus : networkStatus) }
    if readouts.battery, let battery { parts.append(String(localized: "BAT \(battery.percentage)%")) }
    return parts
  }
}

extension MonitorFormat {
  /// "830K", "1.2M", "45M": the network readout in the menu bar, always four characters
  /// wide (figure spaces in front), so the item keeps its width as the rate changes.
  static func compactRate(_ bytesPerSecond: Double) -> String {
    let kilo = bytesPerSecond.isFinite ? max(bytesPerSecond, 0) / 1000 : 0
    let text: String
    switch kilo {
    case ..<999.5: text = "\(Int(kilo.rounded()))K"
    case ..<9_950: text = String(format: "%.1fM", kilo / 1000)
    case ..<999_500: text = "\(Int((kilo / 1000).rounded()))M"
    default: text = String(format: "%.1fG", kilo / 1_000_000)
    }
    return String(repeating: "\u{2007}", count: max(0, 4 - text.count)) + text
  }
}
