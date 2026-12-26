// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// Several docks to switch between, and profiles as files (phase 5).
@Suite("Dock profiles")
struct DockProfilesTests {
  private let homeItems: [DockItem] = [.app("com.apple.finder"), .divider, .runningApps, .divider, .trash]
  private let workItems: [DockItem] = [.app("com.apple.finder"), .app("com.apple.mail"), .trash]

  @Test("the first profile keeps the dock in use as Main and becomes the active one")
  func firstProfile() {
    var profiles = DockProfiles()
    let work = profiles.add(name: "Work", items: homeItems, settings: DockSettings())
    #expect(profiles.list.map(\.name) == ["Main", "Work"])
    #expect(profiles.active == work.id)
    #expect(profiles.list.allSatisfy { $0.items == homeItems })
  }

  @Test("later profiles bring the active one up to date first")
  func laterProfiles() {
    var profiles = DockProfiles()
    let work = profiles.add(name: "Work", items: homeItems, settings: DockSettings())
    var bigger = DockSettings()
    bigger.iconSize = 70
    let play = profiles.add(name: "Play", items: workItems, settings: bigger)
    #expect(profiles.list.count == 3)
    #expect(profiles.profile(work.id)?.items == workItems)
    #expect(profiles.profile(work.id)?.settings.iconSize == 70)
    #expect(profiles.active == play.id)
  }

  @Test("switching keeps Apple's Dock as it is on this Mac")
  func switchingSettings() {
    var saved = DockSettings()
    saved.hidesSystemDock = false
    saved.hidesInFullScreen = true
    saved.edge = .left
    saved.iconSize = 999
    var current = DockSettings()
    current.hidesSystemDock = true
    current.hidesInFullScreen = false
    let loaded = DockProfiles.settings(loading: saved, over: current)
    #expect(loaded.edge == .left)
    #expect(loaded.iconSize == DockSettings.iconSizeRange.upperBound)
    #expect(loaded.hidesSystemDock)
    #expect(!loaded.hidesInFullScreen)
  }

  @Test("removing: never the one in use; with one left the profiles end")
  func removing() throws {
    var profiles = DockProfiles()
    let work = profiles.add(name: "Work", items: homeItems, settings: DockSettings())
    let play = profiles.add(name: "Play", items: homeItems, settings: DockSettings())
    profiles.remove(play.id)
    #expect(profiles.list.count == 3)
    profiles.remove(work.id)
    #expect(profiles.list.map(\.name) == ["Main", "Play"])
    let main = try #require(profiles.list.first)
    profiles.remove(main.id)
    #expect(profiles.list.isEmpty)
    #expect(profiles.active == nil)
  }

  @Test("names: trimmed, never empty, numbered when taken, also on rename")
  func names() throws {
    var profiles = DockProfiles()
    profiles.add(name: "  Work ", items: homeItems, settings: DockSettings())
    profiles.add(name: "work", items: homeItems, settings: DockSettings())
    profiles.add(name: "", items: homeItems, settings: DockSettings())
    #expect(profiles.list.map(\.name) == ["Main", "Work", "work 2", "Dock"])
    let dock = try #require(profiles.list.last)
    profiles.rename(dock.id, to: "Main")
    #expect(profiles.list.last?.name == "Main 2")
    profiles.rename(dock.id, to: "Dock")
    #expect(profiles.list.last?.name == "Dock")
  }

  @Test("saved profiles: an active id that is not in the list reads as none")
  func decoding() throws {
    var profiles = DockProfiles()
    profiles.add(name: "Work", items: homeItems, settings: DockSettings())
    let data = try JSONEncoder().encode(profiles)
    #expect(try JSONDecoder().decode(DockProfiles.self, from: data) == profiles)
    let stray = #"{"active":"\#(UUID().uuidString)","list":[]}"#
    let read = try JSONDecoder().decode(DockProfiles.self, from: Data(stray.utf8))
    #expect(read.active == nil)
    #expect(try JSONDecoder().decode(DockProfiles.self, from: Data("{}".utf8)) == DockProfiles())
  }

  @Test("profile files: read back without the icons chosen on this Mac; added without switching")
  func files() throws {
    var settings = DockSettings()
    settings.customIcons = ["com.apple.mail": "/Users/someone/Library/Application Support/x.png"]
    settings.look = DockLook(style: .solid, tint: "#2B2B2E")
    let profile = DockProfile(id: UUID(), name: "Work", items: workItems, settings: settings)
    let data = try DockProfileFile(profile: profile).encoded()
    #expect(String(bytes: data, encoding: .utf8)?.contains("someone") == false)
    let file = try #require(DockProfileFile.decode(data))
    #expect(file.items == workItems)
    #expect(file.settings.look == settings.look)
    #expect(file.settings.customIcons.isEmpty)
    #expect(DockProfileFile.decode(try DockThemeFile(name: "x", look: DockLook()).encoded()) == nil)

    var profiles = DockProfiles()
    let added = profiles.adding(imported: file, items: homeItems, settings: DockSettings())
    #expect(profiles.list.map(\.name) == ["Main", "Work"])
    #expect(profiles.active != added.id)
    #expect(profiles.profile(added.id)?.items == workItems)
  }
}
