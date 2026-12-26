// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Monitor

/// Nothing is opened here: only which press means what.
@Suite("Monitor alert buttons")
@MainActor
struct SystemAlertActionsTests {
  @Test("Monitor knows its own buttons and no one else's")
  func kinds() {
    #expect(SystemAlertActions.kind(of: SystemAlertActions.activityMonitor.id) == .activityMonitor)
    #expect(SystemAlertActions.kind(of: SystemAlertActions.storage.id) == .storage)
    #expect(SystemAlertActions.kind(of: "repeat") == nil)
    #expect(SystemAlertActions.activityMonitor.id.hasPrefix("monitor."))
    #expect(SystemAlertActions.storage.id.hasPrefix("monitor."))
  }

  @Test("the Storage pane has a settings address")
  func storage() {
    #expect(SystemAlertActions.storageSettings?.scheme == "x-apple.systempreferences")
  }
}
