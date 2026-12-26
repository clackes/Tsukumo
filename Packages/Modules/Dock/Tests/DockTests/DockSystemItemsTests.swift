// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// Badges, minimised windows and live icons (phase 4).
@Suite("Dock badges, minimised windows and live icons")
@MainActor
struct DockSystemItemsTests {
  private func app(_ title: String, url: String? = nil, label: String?) -> SystemDockEntry {
    SystemDockEntry(kind: .app, title: title, url: url.map { URL(fileURLWithPath: $0) }, statusLabel: label)
  }

  private func window(_ title: String) -> SystemDockEntry {
    SystemDockEntry(kind: .minimizedWindow, title: title)
  }

  @Test("Apple's Dock items: apps and minimised windows by subrole, the rest ignored")
  func kinds() {
    #expect(SystemDockItems.kind(subrole: "AXApplicationDockItem") == .app)
    #expect(SystemDockItems.kind(subrole: "AXMinimizedWindowDockItem") == .minimizedWindow)
    #expect(SystemDockItems.kind(subrole: "AXTrashDockItem") == .other)
    #expect(SystemDockItems.kind(subrole: nil) == .other)
  }

  @Test("badges by the app's URL, else by its name; blank labels and other items left out")
  func badges() {
    let entries = [
      app("Mail", url: "/System/Applications/Mail.app", label: "3"),
      app("Messaggi", label: "12"),
      app("Notes", url: "/System/Applications/Notes.app", label: "  "),
      app("Music", url: "/System/Applications/Music.app", label: nil),
      SystemDockEntry(kind: .other, title: "Downloads", statusLabel: "1"),
    ]
    let badges = SystemDockItems.badges(
      entries, bundleIDAt: { "id." + $0.deletingPathExtension().lastPathComponent },
      bundleIDByName: ["Messaggi": "com.apple.MobileSMS"])
    #expect(badges == ["id.Mail": "3", "com.apple.MobileSMS": "12"])
    #expect(
      SystemDockItems.label(" 3 ") == "3" && SystemDockItems.label(" ") == nil && SystemDockItems.label(nil) == nil)
  }

  @Test("minimised windows keep the Dock's order; each owner is used once; unknown ones have none")
  func minimized() {
    let entries = [window("Untitled"), app("Mail", label: nil), window("Untitled"), window("Report"), window("Lost")]
    let windows = SystemDockItems.minimized(
      entries, owners: ["Untitled": ["com.apple.TextEdit", "com.apple.Preview"], "Report": ["com.apple.Pages"]])
    #expect(windows.map(\.id) == ["window:0", "window:1", "window:2", "window:3"])
    #expect(windows.map(\.bundleID) == ["com.apple.TextEdit", "com.apple.Preview", "com.apple.Pages", nil])
  }

  @Test("tiles: badges on kept and running apps, minimised windows in a group before the Trash")
  func tiles() {
    let items: [DockItem] = [
      .app("com.apple.finder"), .app("com.apple.mail"), .divider, .runningApps, .divider, .trash,
    ]
    let running = [
      RunningApp(bundleID: "com.apple.mail", name: "Mail"), RunningApp(bundleID: "test.chat", name: "Chat"),
    ]
    let windows = [
      MinimizedWindow(id: "window:0", title: "Inbox", bundleID: "com.apple.mail"),
      MinimizedWindow(id: "window:1", title: "", bundleID: "test.chat"),
    ]
    let tiles = DockItems.tiles(
      items: items, running: running, installedName: { $0 == "com.apple.finder" ? "Finder" : nil },
      badges: ["com.apple.mail": "2", "test.chat": "9+"], minimized: windows)
    #expect(
      tiles.map(\.id) == [
        "app:com.apple.finder", "app:com.apple.mail", "divider:2", "app:test.chat", "divider:4", "window:0", "window:1",
        "trash",
      ])
    #expect(tiles.map(\.badge) == [nil, "2", nil, "9+", nil, nil, nil, nil])
    #expect(tiles[5].name == "Inbox")
    #expect(tiles[6].name == "Chat")
    #expect(tiles[5].kind == .window(id: "window:0", bundleID: "com.apple.mail"))
    #expect(!DockItems.canDrag(tiles[5]) && !DockItems.canRemove(tiles[5]))
    #expect(DockItems.removing(tiles[5], from: items) == items)
    // Without a divider before the Trash the windows bring their own.
    let bare = DockItems.tiles(
      items: [.app("com.apple.finder"), .trash], running: [], installedName: { _ in "Finder" }, minimized: windows)
    #expect(bare.map(\.id) == ["app:com.apple.finder", "divider:windows", "window:0", "window:1", "trash"])
  }

  @Test("live icons: Calendar changes with the day, Clock with the minute; the timer waits for the next")
  func liveIcons() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
    let date = try #require(
      calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 23, minute: 59, second: 30)))
    let later = date.addingTimeInterval(40)
    #expect(
      LiveIcons.isLive(LiveIcons.calendarApp) && LiveIcons.isLive(LiveIcons.clockApp)
        && !LiveIcons.isLive("com.apple.mail"))
    #expect(
      LiveIcons.stamp(bundleID: LiveIcons.clockApp, date: date, calendar: calendar)
        != LiveIcons.stamp(bundleID: LiveIcons.clockApp, date: later, calendar: calendar))
    #expect(
      LiveIcons.stamp(bundleID: LiveIcons.calendarApp, date: date, calendar: calendar)
        != LiveIcons.stamp(bundleID: LiveIcons.calendarApp, date: later, calendar: calendar))
    #expect(
      LiveIcons.stamp(bundleID: LiveIcons.calendarApp, date: date, calendar: calendar)
        == LiveIcons.stamp(bundleID: LiveIcons.calendarApp, date: date.addingTimeInterval(-3600), calendar: calendar))
    let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23)))
    #expect(
      LiveIcons.nextChange(after: date, bundleIDs: [LiveIcons.clockApp, LiveIcons.calendarApp], calendar: calendar)
        == midnight)
    let noon = try #require(
      calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 12, minute: 0, second: 10)))
    #expect(
      LiveIcons.nextChange(after: noon, bundleIDs: [LiveIcons.clockApp], calendar: calendar)
        == noon.addingTimeInterval(50))
    #expect(LiveIcons.nextChange(after: noon, bundleIDs: [LiveIcons.calendarApp], calendar: calendar) == midnight)
    #expect(LiveIcons.nextChange(after: noon, bundleIDs: ["com.apple.mail"], calendar: calendar) == nil)
    for bundleID in [LiveIcons.calendarApp, LiveIcons.clockApp] {
      let image = try #require(LiveIcons.image(bundleID: bundleID, pixels: 104, date: date, calendar: calendar))
      #expect(image.width == 104 && image.height == 104)
    }
    let windowIcon = try #require(MinimizedIcon.image(appIcon: nil, pixels: 64))
    #expect(windowIcon.width == 64)
  }

  @Test("badges and minimised windows are on by default, also in saves from before phase 4")
  func settings() throws {
    let old = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"edge":"left"}"#.utf8))
    #expect(old.showsBadges && old.showsMinimizedWindows)
    var settings = DockSettings()
    settings.showsBadges = false
    let back = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(!back.showsBadges && back.showsMinimizedWindows)
  }
}
