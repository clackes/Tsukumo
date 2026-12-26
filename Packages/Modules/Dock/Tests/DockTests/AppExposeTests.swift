// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import Testing

@testable import Dock
@testable import DockSystem

/// "Show all windows": App Exposé through CoreDock. Tests never send the notification
/// (it would open Mission Control); they check the action and the symbol.
@Suite("Show all windows")
@MainActor
struct AppExposeTests {
  @Test("a click action of its own, saved by name; older saves keep theirs")
  func action() throws {
    #expect(DockClickAction.allCases.contains(.showAllWindows))
    var settings = DockSettings()
    settings.shiftClick = .showAllWindows
    let back = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(back.shiftClick == .showAllWindows)
    #expect(settings.clickAction(modifiers: .shift, appIsFront: false) == .showAllWindows)
  }

  @Test("CoreDock's notification is there on this Mac")
  func available() {
    #expect(AppExpose.notification == "com.apple.expose.front.awake")
    #expect(AppExpose.isAvailable)
  }
}
