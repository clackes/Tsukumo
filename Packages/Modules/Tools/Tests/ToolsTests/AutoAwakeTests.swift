// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import Testing

@testable import Tools

@MainActor
@Suite("Tools: keep awake automatically")
struct AutoAwakeTests {
  private typealias App = AutoAwake.RunningApp

  @Test("an open app from the list wins, then power; nothing otherwise")
  func reasons() {
    var rules = AutoAwake.Rules()
    let running = [
      App(bundleID: "com.apple.Safari", name: "Safari"),
      App(bundleID: "com.apple.dt.Xcode", name: "Xcode"),
    ]
    #expect(AutoAwake.reason(for: rules, running: running, onPower: true) == nil)
    rules.whileOnPower = true
    #expect(AutoAwake.reason(for: rules, running: running, onPower: true) == .power)
    #expect(AutoAwake.reason(for: rules, running: running, onPower: false) == nil)
    rules.apps = ["com.apple.dt.Xcode"]
    #expect(AutoAwake.reason(for: rules, running: running, onPower: true) == .app("Xcode"))
    #expect(AutoAwake.reason(for: rules, running: [], onPower: false) == nil)
  }

  @Test("adding apps keeps the order and skips duplicates and empty identifiers")
  func adding() {
    let first = AppListRows.adding(["b", "a", "b", ""], to: [])
    #expect(AppListRows.adding(["a", "c"], to: first) == ["b", "a", "c"])
  }

  @Test("saved rules: missing or broken keys take the defaults")
  func decoding() throws {
    let empty = try JSONDecoder().decode(AutoAwake.Rules.self, from: Data("{}".utf8))
    #expect(empty == AutoAwake.Rules())
    let broken = try JSONDecoder().decode(
      AutoAwake.Rules.self, from: Data(#"{"apps":"x","whileOnPower":true}"#.utf8))
    #expect(broken.apps.isEmpty)
    #expect(broken.whileOnPower)
  }

  @Test("with no rules nothing listens; setting and clearing a rule adds and removes the listeners")
  func listeners() {
    let bag = ResourceBag()
    let auto = AutoAwake(resources: bag)
    auto.start()
    #expect(bag.isEmpty)
    auto.rules.apps = ["dev.local.none"]
    #expect(bag.count == 2)
    auto.rules.whileOnPower = true
    #expect(bag.count == 3)
    auto.rules = AutoAwake.Rules()
    #expect(bag.isEmpty)
    #expect(auto.reason == nil)
    auto.stop()
    bag.close()
  }
}
