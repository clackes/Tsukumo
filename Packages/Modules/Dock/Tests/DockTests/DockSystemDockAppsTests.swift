// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Testing

@testable import Dock

/// DockFix's "Apps from Apple's Dock": only the missing apps join, after the kept ones.
@Suite("Apps from Apple's Dock")
struct DockSystemDockAppsTests {
  private let items: [DockItem] = [
    .app(DockItems.finder), .app("com.apple.Safari"), .widget(id: "islands.clock", columns: 1),
    .app("com.apple.Music"), .divider, .runningApps, .divider,
    .appFolder(id: "work", name: "Work", apps: ["com.apple.Notes"]), .trash,
  ]

  @Test("the apps the dock lacks, once each, in Apple's order")
  func missing() {
    let pinned = [
      "com.apple.Safari", "com.apple.Mail", "com.apple.Notes", "com.apple.Maps", "com.apple.Mail",
      "com.apple.Photos", "com.apple.Music",
    ]
    #expect(
      DockItems.missing(pinned, in: items, hidden: ["com.apple.Photos"]) == ["com.apple.Mail", "com.apple.Maps"])
    #expect(DockItems.missing(["com.apple.Safari"], in: items, hidden: []).isEmpty)
  }

  @Test("they go after the last kept app; nothing else moves")
  func adding() {
    let added = DockItems.adding(["com.apple.Mail", "com.apple.Maps"], to: items)
    #expect(
      Array(added.prefix(6)) == [
        .app(DockItems.finder), .app("com.apple.Safari"), .widget(id: "islands.clock", columns: 1),
        .app("com.apple.Music"), .app("com.apple.Mail"), .app("com.apple.Maps"),
      ])
    #expect(Array(added.dropFirst(6)) == Array(items.dropFirst(4)))
    #expect(DockItems.adding([], to: items) == items)
    #expect(
      DockItems.adding(["com.apple.Mail"], to: [.divider, .trash]) == [.app("com.apple.Mail"), .divider, .trash])
  }
}
