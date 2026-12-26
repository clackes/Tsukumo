// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import MenuBar

@Suite("MenuBar baseline and sync")
struct MenuBarBaselineTests {
  private func freshDefaults() throws -> UserDefaults {
    let name = "tsukumo.tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defaults.removePersistentDomain(forName: name)
    return defaults
  }

  @Test("the first recorded value wins: later writes do not overwrite the original")
  func recordsOnlyOnce() throws {
    let defaults = try freshDefaults()
    MenuBarBaseline.recordSystemItem(.sound, current: nil, in: defaults)
    MenuBarBaseline.recordSystemItem(.sound, current: 8, in: defaults)
    MenuBarBaseline.recordApplications(["a"], states: ["a": true], in: defaults)
    MenuBarBaseline.recordApplications(["a", "b"], states: ["a": false], in: defaults)
    #expect(MenuBarBaseline.systemItems(in: defaults) == ["Sound": MenuBarBaseline.absent])
    #expect(MenuBarBaseline.applications(in: defaults) == ["a": 1, "b": MenuBarBaseline.absent])
  }

  @Test("unregistered apps go back to visible, hidden ones stay hidden")
  func restorePlan() {
    let plan = MenuBarBaseline.applicationsToRestore(["a": 1, "b": 0, "c": MenuBarBaseline.absent])
    #expect(plan.allow == ["a", "c"])
    #expect(plan.deny == ["b"])
  }

  @Test("before 0.2.0, apps hidden through Tsukumo were visible")
  func migration() throws {
    let defaults = try freshDefaults()
    defaults.set(["x", "y"], forKey: MenuBarPreferenceKeys.hiddenApplications)
    MenuBarBaseline.migrateIfNeeded(in: defaults)
    #expect(MenuBarBaseline.applications(in: defaults) == ["x": 1, "y": 1])
  }

  @Test("apps shown again elsewhere leave the list, apps hidden elsewhere join it")
  func syncApplications() {
    let synced = MenuBarSync.hiddenApplications(
      saved: ["shownAgain", "stillHidden"],
      states: ["shownAgain": true, "stillHidden": false, "hiddenInSettings": false, "com.apple.x": false])
    #expect(synced == ["stillHidden", "hiddenInSettings"])
  }

  @Test("system elements follow the bar")
  func syncSystemItems() {
    let synced = MenuBarSync.hiddenSystemItems(
      saved: [.sound, .focus], shown: [.sound: true, .focus: false, .wifi: false, .bluetooth: true])
    #expect(synced == [.focus, .wifi])
  }
}
