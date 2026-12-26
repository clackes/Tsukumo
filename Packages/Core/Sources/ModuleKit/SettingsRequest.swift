// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// A module asking for its page of Tsukumo's Settings, from its own menus (the
/// Dock's "Dock Settings…", as DockFix's Settings entry). The app listens on the bus;
/// modules never reach the app or each other directly (DESIGN.md §4.3).
public struct SettingsRequest: Sendable, Equatable {
  public let moduleID: String

  public init(moduleID: String) {
    self.moduleID = moduleID
  }
}

extension EventChannel where Payload == SettingsRequest {
  /// Pages of Settings asked for. Only the latest matters.
  public static var settingsRequests: EventChannel<SettingsRequest> {
    EventChannel("settings.requests", buffering: .newest(1))
  }
}

extension EventBus {
  /// Asks the app for `moduleID`'s page of Settings, from a menu or a button: the
  /// request goes out on its own task, so the caller does not wait.
  public nonisolated func requestSettings(of moduleID: String) {
    Task { await publish(SettingsRequest(moduleID: moduleID), on: .settingsRequests) }
  }
}

extension ModuleRegistry {
  /// The app's way to hear modules asking for their Settings page.
  public func settingsRequests() async -> (stream: AsyncStream<SettingsRequest>, subscription: EventSubscription) {
    await events.subscribe(to: .settingsRequests)
  }

  /// Whether a request names a registered module.
  public func isKnown(_ request: SettingsRequest) -> Bool {
    entries.contains { $0.descriptor.id == request.moduleID }
  }
}
