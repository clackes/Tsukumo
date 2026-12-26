// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// DockFix's "Position of Apple's Dock": where the hidden system Dock waits.
@Suite("Apple's Dock's edge")
struct DockSystemDockEdgeTests {
  @Test("it follows the bar by default; a chosen edge wins")
  func orientation() {
    var settings = DockSettings()
    settings.edge = .left
    #expect(settings.systemDockEdge == nil)
    #expect(settings.systemDockOrientation == "left")
    settings.systemDockEdge = .right
    #expect(settings.systemDockOrientation == "right")
  }

  @Test("saved and kept across profiles, as it belongs to this Mac")
  func kept() throws {
    var settings = DockSettings()
    settings.systemDockEdge = .bottom
    let decoded = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(decoded.systemDockEdge == .bottom)
    #expect(try JSONDecoder().decode(DockSettings.self, from: Data("{}".utf8)).systemDockEdge == nil)
    let profile = DockSettings()
    #expect(DockProfiles.settings(loading: profile, over: settings).systemDockEdge == .bottom)
  }
}
