// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Monitor

@MainActor
@Suite("Monitor: network facts")
struct NetworkFactsTests {
  @Test("totals add up every physical interface from the first sample on")
  func totals() {
    let model = MonitorModel()
    #expect(model.totalReceivedBytes == nil)
    model.update(
      SystemMetricsSample(
        timestamp: .now, cpuTicks: [1, 1, 1, 1], memoryUsedBytes: 1, memoryTotalBytes: 2,
        network: [
          "en0": NetworkCounters(received: 5_000_000_000, sent: 100),
          "pdp_ip0": NetworkCounters(received: 2_000, sent: 50),
        ],
        diskUsedBytes: 1, diskTotalBytes: 2, battery: nil))
    #expect(model.totalReceivedBytes == 5_000_002_000)
    #expect(model.totalSentBytes == 150)
  }

  @Test("the first usable address: link-local and empty ones are skipped")
  func address() {
    #expect(NetworkAddress.firstAddress(in: ["Addresses": ["192.168.1.20", "10.0.0.2"]]) == "192.168.1.20")
    #expect(NetworkAddress.firstAddress(in: ["Addresses": ["169.254.3.4", "10.0.0.2"]]) == "10.0.0.2")
    #expect(NetworkAddress.firstAddress(in: ["Addresses": ["0.0.0.0"]]) == nil)
    #expect(NetworkAddress.firstAddress(in: [:]) == nil)
  }

  @Test("totals use decimal units like the Finder")
  func format() {
    let text = MonitorFormat.total(12_300_000_000)
    #expect(text.contains("12") && text.contains("GB"))
    #expect(MonitorFormat.total(840_000_000).contains("MB"))
  }

  @Test("a real read of this Mac's address does not crash and looks like IPv4 when present")
  func liveAddress() {
    if let address = NetworkAddress.primaryIPv4() {
      #expect(address.split(separator: ".").count == 4)
    }
  }
}
