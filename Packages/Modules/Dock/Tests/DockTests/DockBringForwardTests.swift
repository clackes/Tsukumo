// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import Testing

@testable import Dock

/// DockFix's "Bring all windows forward": on, as Apple's Dock; off, only the app's
/// main and key windows come forward.
@Suite("Bring all windows forward")
@MainActor
struct DockBringForwardTests {
  @Test("on by default, also for settings saved before")
  func defaults() throws {
    #expect(DockSettings().bringsAllWindows)
    #expect(DockSettings().activationOptions == [.activateAllWindows])
    let old = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"showsWindowsInMenu": false}"#.utf8))
    #expect(old.bringsAllWindows)
  }

  @Test("off, the app comes forward with its main and key windows only")
  func off() throws {
    var settings = DockSettings()
    settings.bringsAllWindows = false
    #expect(settings.activationOptions.isEmpty)
    let saved = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(!saved.bringsAllWindows)
  }

  @Test("DockFix's switch comes along")
  func imported() throws {
    let file = #"{"items": [], "behavior": {"bringAllWindowsForward": false}}"#
    #expect(try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings.bringsAllWindows == false)
  }
}
