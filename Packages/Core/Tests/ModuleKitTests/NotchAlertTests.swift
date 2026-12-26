// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import Testing

@Suite("Notch alerts")
struct NotchAlertTests {
  @Test("an alert published on the bus reaches the subscriber")
  func delivery() async {
    let bus = EventBus()
    let (stream, subscription) = await bus.subscribe(to: .notchAlerts)
    defer { subscription.cancel() }
    let alert = NotchAlert(symbol: "timer", short: "Done", title: "Timer finished", tint: .orange)
    await bus.publish(alert, on: .notchAlerts)
    var iterator = stream.makeAsyncIterator()
    #expect(await iterator.next() == alert)
  }

  @Test("with nobody listening, publishing is harmless")
  func nobodyListening() async {
    let bus = EventBus()
    await bus.publish(NotchAlert(symbol: "timer", short: "", title: "", tint: .green), on: .notchAlerts)
    #expect(await bus.subscriberCount(of: .notchAlerts) == 0)
  }

  @Test("alerts carry no buttons unless given; each has its own identity")
  func actions() {
    let plain = NotchAlert(symbol: "timer", short: "Done", title: "Timer finished", tint: .orange)
    #expect(plain.actions.isEmpty)
    #expect(NotchAlert(symbol: "timer", short: "", title: "", tint: .orange).id != plain.id)
    let card = NotchAlert(
      symbol: "timer", short: "Done", title: "Timer finished", tint: .orange,
      actions: [.init(id: "repeat", title: "Repeat", symbol: "arrow.clockwise", isPrimary: true)])
    #expect(card.actions.map(\.id) == ["repeat"])
    #expect(card.actions.first?.isPrimary == true)
  }

  @Test("a pressed button travels back on its own channel")
  func response() async {
    let bus = EventBus()
    let (stream, subscription) = await bus.subscribe(to: .notchAlertResponses)
    defer { subscription.cancel() }
    let response = NotchAlertResponse(alertID: UUID(), actionID: "repeat")
    await bus.publish(response, on: .notchAlertResponses)
    var iterator = stream.makeAsyncIterator()
    #expect(await iterator.next() == response)
  }
}
