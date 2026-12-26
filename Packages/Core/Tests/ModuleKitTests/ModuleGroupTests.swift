// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import ModuleKit

@MainActor
@Suite("Module groups and the shared battery warning")
struct ModuleGroupTests {
  private func entry(_ id: String, _ group: ModuleGroup) -> ModuleEntry {
    ModuleEntry(
      descriptor: ModuleDescriptor(
        id: id, nameKey: id, group: group, symbol: "circle", tint: .blue, energyClass: .zero)
    ) { _ in fatalError("never instantiated") }
  }

  @Test("groups come in their own order, modules as registered, and none is lost")
  func sections() {
    let entries = [entry("a", .system), entry("b", .islands), entry("c", .system), entry("d", .islands)]
    let sections = ModuleGroup.sections(of: entries)
    #expect(sections.map(\.group) == [.islands, .system])
    #expect(sections.map { $0.entries.map(\.descriptor.id) } == [["b", "d"], ["a", "c"]])
  }

  struct Former: Sendable {
    let island: Bool?
    let monitor: Bool?
    let enabled: [String]
    let isOn: Bool
  }

  @Test(
    "the two former switches become one, and who had the warning keeps it",
    arguments: [
      Former(island: nil, monitor: nil, enabled: [], isOn: true),
      Former(island: false, monitor: true, enabled: ["island", "monitor"], isOn: true),
      Former(island: false, monitor: false, enabled: ["island", "monitor"], isOn: false),
      Former(island: false, monitor: nil, enabled: ["island"], isOn: false),
      Former(island: nil, monitor: false, enabled: ["monitor"], isOn: false),
      Former(island: nil, monitor: false, enabled: ["island", "monitor"], isOn: true),
    ])
  func migration(former: Former) throws {
    let name = "tsukumo.tests.battery.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let prefix = "dev.local.tsukumo.settings"
    if let island = former.island {
      defaults.set(try JSONEncoder().encode(island), forKey: "\(prefix).island.batteryAlerts")
    }
    if let monitor = former.monitor {
      defaults.set(Data(#"{"memory":true,"battery":\#(monitor)}"#.utf8), forKey: "\(prefix).monitor.alerts")
    }
    defaults.set(former.enabled, forKey: "enabledModules")
    #expect(ModuleSettingsStore(defaults: defaults).batteryWarning.isOn == former.isOn)
    // Decided once: turning modules on or off later does not change it.
    defaults.set([String](), forKey: "enabledModules")
    let store = ModuleSettingsStore(defaults: defaults)
    #expect(store.batteryWarning.isOn == former.isOn)
    store.batteryWarning.isOn.toggle()
    #expect(ModuleSettingsStore(defaults: defaults).batteryWarning.isOn != former.isOn)
  }
}
