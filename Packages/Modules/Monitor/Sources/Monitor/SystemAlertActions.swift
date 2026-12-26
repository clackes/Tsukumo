// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import ModuleKit

/// The buttons on Monitor's alert cards under the notch, as NotchNook's cards: memory,
/// heat and a busy processor offer Activity Monitor; low disk space, the Storage pane of
/// System Settings. The battery alerts have none. A press comes back on the event bus.
@MainActor
enum SystemAlertActions {
  enum Kind: Equatable {
    case activityMonitor, storage
  }

  static let activityMonitor = NotchAlert.Action(
    id: "monitor.activityMonitor", title: String(localized: "Activity Monitor"), symbol: "waveform.path.ecg",
    isPrimary: true)
  static let storage = NotchAlert.Action(
    id: "monitor.storage", title: String(localized: "Storage"), symbol: "internaldrive", isPrimary: true)

  static let storageSettings = URL(string: "x-apple.systempreferences:com.apple.settings.Storage")

  /// Monitor's buttons only; another module's press is not Monitor's business.
  static func kind(of actionID: String) -> Kind? {
    switch actionID {
    case activityMonitor.id: .activityMonitor
    case storage.id: .storage
    default: nil
    }
  }

  static func perform(_ kind: Kind) {
    switch kind {
    case .activityMonitor: ActivityMonitorApp.open()
    case .storage: if let storageSettings { NSWorkspace.shared.open(storageSettings) }
    }
  }
}

extension MonitorModule {
  /// The presses on Monitor's cards: one suspended task while Monitor runs, woken only
  /// when a card button is pressed.
  func listenForAlertButtons() async {
    let (stream, subscription) = await context.events.subscribe(to: .notchAlertResponses)
    context.resources.addSubscription(subscription)
    let task = Task {
      for await response in stream {
        if let kind = SystemAlertActions.kind(of: response.actionID) { SystemAlertActions.perform(kind) }
      }
    }
    context.resources.addTask(task)
  }
}
