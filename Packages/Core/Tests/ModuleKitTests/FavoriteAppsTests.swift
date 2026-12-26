// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import ModuleKit

@Suite("Shared list of apps")
@MainActor
struct FavoriteAppsTests {
  private func store(_ name: String = UUID().uuidString) throws -> (UserDefaults, ModuleSettingsStore) {
    let defaults = try #require(UserDefaults(suiteName: "favorites-\(name)"))
    defaults.removePersistentDomain(forName: "favorites-\(name)")
    return (defaults, ModuleSettingsStore(defaults: defaults))
  }

  @Test("the first time it holds the apps the dock keeps, folders included, without Finder")
  func seeded() throws {
    let (defaults, _) = try store()
    let items = #"""
      [{"app":{"_0":"com.apple.finder"}},{"app":{"_0":"a"}},{"divider":{}},
       {"widget":{"id":"w","columns":2}},{"appFolder":{"id":"f","name":"Apps","apps":["b","a"]}},{"trash":{}}]
      """#
    defaults.set(Data(items.utf8), forKey: "dev.local.tsukumo.settings.dock.items")
    #expect(ModuleSettingsStore(defaults: defaults).shared(FavoriteApps.self).apps == ["a", "b"])
  }

  @Test("one instance for every module; changes are saved, each app once")
  func sharedAndSaved() throws {
    let (defaults, store) = try store()
    let list = store.shared(FavoriteApps.self)
    #expect(list === store.shared(FavoriteApps.self) && list.apps.isEmpty)
    list.add(["a", "b", "a", FavoriteApps.finder])
    list.remove("a")
    list.add(["c"])
    #expect(ModuleSettingsStore(defaults: defaults).shared(FavoriteApps.self).apps == ["b", "c"])
  }
}
