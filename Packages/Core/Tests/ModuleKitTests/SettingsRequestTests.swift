// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import Testing

/// Modules asking for their Settings page, heard by the app through the registry.
@Suite("Settings requests")
@MainActor
struct SettingsRequestTests {
  @Test("a request published on the bus reaches the registry's listener")
  func delivery() async {
    let bus = EventBus()
    let registry = ModuleRegistry(events: bus)
    let (stream, subscription) = await registry.settingsRequests()
    defer { subscription.cancel() }
    await bus.publish(SettingsRequest(moduleID: "dock"), on: .settingsRequests)
    var iterator = stream.makeAsyncIterator()
    #expect(await iterator.next() == SettingsRequest(moduleID: "dock"))
  }

  @Test("only registered modules are known")
  func known() {
    let registry = ModuleRegistry()
    #expect(!registry.isKnown(SettingsRequest(moduleID: "dock")))
  }

  @Test("a menu's request goes out without waiting")
  func fromAMenu() async {
    let bus = EventBus()
    let (stream, subscription) = await bus.subscribe(to: .settingsRequests)
    defer { subscription.cancel() }
    bus.requestSettings(of: "islands")
    var iterator = stream.makeAsyncIterator()
    #expect(await iterator.next() == SettingsRequest(moduleID: "islands"))
  }
}
