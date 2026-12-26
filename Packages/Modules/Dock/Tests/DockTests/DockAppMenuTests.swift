// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import Testing

@testable import Dock

/// DockFix's Context Menus: an app's menu in groups, each on or off, in the user's order.
@Suite("App menu sections")
@MainActor
struct DockAppMenuTests {
  @Test("DockFix's order, every group on, by default")
  func defaults() {
    let layout = DockAppMenuLayout()
    #expect(layout.shown == [.windows, .appCommands, .windowActions, .quit, .keep, .badge, .icon])
    #expect(DockSettings().appMenu == layout)
  }

  @Test("groups move one place at a time and turn off")
  func editing() {
    var layout = DockAppMenuLayout()
    layout.move(.quit, by: -1)
    layout.move(.windows, by: -1)
    layout.move(.icon, by: 1)
    #expect(layout.order == [.windows, .appCommands, .quit, .windowActions, .keep, .badge, .icon])
    layout.set(.badge, on: false)
    #expect(!layout.isOn(.badge) && !layout.shown.contains(.badge))
    layout.set(.badge, on: true)
    #expect(layout.shown.count == 7)
  }

  @Test("a save keeps its order; unknown groups go, missing ones take their place")
  func coding() throws {
    var layout = DockAppMenuLayout(order: [.icon, .quit])
    #expect(layout.order == [.windows, .appCommands, .windowActions, .icon, .quit, .keep, .badge])
    layout.set(.keep, on: false)
    let data = try JSONEncoder().encode(layout)
    #expect(try JSONDecoder().decode(DockAppMenuLayout.self, from: data) == layout)
    let file = #"{"order": ["quit", "spaces", "windows", "quit"], "off": ["recent", "badge"]}"#
    let read = try JSONDecoder().decode(DockAppMenuLayout.self, from: Data(file.utf8))
    // Keep, the Badge and Change Icon follow Quit, as by default.
    #expect(read.order == [.quit, .keep, .badge, .icon, .windows, .appCommands, .windowActions])
    #expect(read.shown == [.quit, .keep, .icon, .windows, .appCommands, .windowActions])
  }

  @Test("older saves without the window list turn its group off")
  func migration() throws {
    let old = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"showsWindowsInMenu": false}"#.utf8))
    #expect(!old.appMenu.isOn(.windows))
    let fresh = try JSONDecoder().decode(DockSettings.self, from: Data("{}".utf8))
    #expect(fresh.appMenu == DockAppMenuLayout())
  }

  @Test("groups are split by one separator; empty ones add nothing")
  func separators() {
    let menu = NSMenu()
    let first = NSMenu()
    first.addItem(NSMenuItem(title: "Window", action: nil, keyEquivalent: ""))
    first.addItem(.separator())
    DockAppMenuLayout.append(first, to: menu)
    DockAppMenuLayout.append(NSMenu(), to: menu)
    let second = NSMenu()
    second.addItem(.separator())
    second.addItem(NSMenuItem(title: "Quit", action: nil, keyEquivalent: ""))
    DockAppMenuLayout.append(second, to: menu)
    #expect(menu.items.map(\.isSeparatorItem) == [false, true, false])
    #expect(menu.items.map(\.title) == ["Window", "", "Quit"])
  }

  @Test("DockFix's order comes along; its empty list leaves the menu as it is")
  func imported() throws {
    let file = #"""
      {"items": [], "behavior": {"appMenuSectionOrder": ["customIcon", "windows", "recentFiles", "windowList"]}}
      """#
    let layout = try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings.appMenu
    #expect(layout.order == [.icon, .windowActions, .quit, .keep, .badge, .windows, .appCommands])
    var settings = DockSettings()
    settings.appMenu.set(.quit, on: false)
    let empty = #"{"items": [], "behavior": {"appMenuSectionOrder": []}}"#
    #expect(try #require(DockFixImport.read(Data(empty.utf8), over: settings)).settings.appMenu == settings.appMenu)
  }

  @Test("Force Quit and Hide Others take their item's place while Option is held")
  func alternates() {
    let menu = NSMenu()
    DockAppMenuLayout.add(
      NSMenuItem(title: "Quit", action: nil, keyEquivalent: ""),
      orWithOption: NSMenuItem(title: "Force Quit", action: nil, keyEquivalent: ""), to: menu)
    #expect(menu.items.map(\.title) == ["Quit", "Force Quit"])
    #expect(!menu.items[0].isAlternate && menu.items[0].keyEquivalentModifierMask.isEmpty)
    #expect(menu.items[1].isAlternate && menu.items[1].keyEquivalentModifierMask == .option)
  }
}
