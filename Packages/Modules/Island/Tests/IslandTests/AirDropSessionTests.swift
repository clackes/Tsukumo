// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import Testing

@testable import Island

/// The shelf's AirDrop hears from the system's service whether the files went. Tests
/// never open the real picker: the service here is a stand-in.
@Suite("AirDrop from the shelf")
@MainActor
struct AirDropSessionTests {
  private let service = NSSharingService(title: "Test", image: NSImage(), alternateImage: nil) {}

  @Test("files sent, or not: the session says which")
  func ends() {
    var heard: [Bool] = []
    let session = AirDropSession { heard.append($0) }
    session.sharingService(service, didShareItems: [])
    session.sharingService(service, didFailToShareItems: [], error: CocoaError(.userCancelled))
    #expect(heard == [true, false])
  }

  @Test("the check stays a moment; the picker is not waited for forever")
  func durations() {
    #expect(AirDropStatus.sentDuration == .milliseconds(1500))
    #expect(AirDropStatus.choosingLimit > AirDropStatus.sentDuration)
    #expect(IslandModel().airDropStatus == .idle)
  }
}
