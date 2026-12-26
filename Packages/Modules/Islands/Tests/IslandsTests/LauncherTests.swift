// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import Testing

@testable import Islands

/// The launcher on the left island (DESIGN.md §2.1.7).
@Suite("Launcher")
struct LauncherTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)
  private func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
  private func name(_ path: String) -> String {
    ((path as NSString).lastPathComponent as NSString).deletingPathExtension
  }

  @Test("recents: newest first; an app that only opened files is listed at its newest file")
  func recents() {
    let apps = [
      LauncherUse(path: "/Applications/Safari.app", lastUsed: ago(30)),
      LauncherUse(path: "/System/Applications/Notes.app", lastUsed: ago(5)),
    ]
    let documents = [
      LauncherUse(path: "/Users/a/Desktop/old.pdf", lastUsed: ago(60), appPath: "/System/Applications/Preview.app"),
      LauncherUse(path: "/Users/a/Desktop/new.pdf", lastUsed: ago(2), appPath: "/System/Applications/Preview.app"),
      LauncherUse(path: "/Users/a/notes.txt", lastUsed: ago(40), appPath: "/System/Applications/Notes.app"),
      LauncherUse(path: "/Users/a/orphan.bin", lastUsed: ago(1)),
    ]
    let list = LauncherIndex.recents(apps: apps, documents: documents, name: name)
    #expect(list.map(\.name) == ["Preview", "Notes", "Safari"])
    #expect(list[0].documents.map(\.name) == ["new.pdf", "old.pdf"])
    #expect(list[0].lastUsed == ago(2))
    #expect(list[1].lastUsed == ago(5))
    #expect(list[1].documents.map(\.name) == ["notes.txt"])
    #expect(list[2].documents.isEmpty)
  }

  @Test("recents: at most twenty files per app and forty apps; the same file once")
  func limits() {
    let app = "/Applications/Editor.app"
    let documents = (0..<30).map { LauncherUse(path: "/Users/a/f\($0).txt", lastUsed: ago(Double($0)), appPath: app) }
    let list = LauncherIndex.recents(apps: [], documents: documents + [documents[0]], name: name)
    #expect(list.first?.documents.count == LauncherIndex.documentsPerApp)
    #expect(list.first?.documents.first?.name == "f0.txt")
    let apps = (0..<50).map { LauncherUse(path: "/Applications/A\($0).app", lastUsed: ago(Double($0))) }
    #expect(LauncherIndex.recents(apps: apps, documents: [], name: name).count == LauncherIndex.appLimit)
  }

  @Test("apps a person opens: not helpers inside apps, not CoreServices pieces but Finder")
  func listedApps() {
    #expect(LauncherIndex.isListedApp("/Applications/Safari.app"))
    #expect(LauncherIndex.isListedApp("/System/Library/CoreServices/Finder.app"))
    #expect(!LauncherIndex.isListedApp("/System/Library/CoreServices/DiskImageMounter.app"))
    #expect(!LauncherIndex.isListedApp("/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app"))
    #expect(!LauncherIndex.isListedApp("/Applications/Tool"))
  }

  @Test("files a person opened: in the home folder, not in Library or hidden folders")
  func listedDocuments() {
    #expect(LauncherIndex.isListedDocument("/Users/a/Desktop/x.pdf", home: "/Users/a"))
    #expect(!LauncherIndex.isListedDocument("/Users/a/Library/Caches/x.db", home: "/Users/a"))
    #expect(!LauncherIndex.isListedDocument("/Users/a/.config/x.json", home: "/Users/a"))
    #expect(!LauncherIndex.isListedDocument("/Users/a/src/.git/HEAD", home: "/Users/a"))
    #expect(!LauncherIndex.isListedDocument("/Users/ab/x.pdf", home: "/Users/a"))
  }

  @Test("search: names starting with the text first, then words, then anywhere; accents ignored")
  func search() {
    let apps = ["Promemoria", "Note", "Anteprima", "Calcolatrice", "Mappe"].map {
      LauncherApp(path: "/Applications/\($0).app", name: $0, lastUsed: now)
    }
    let documents = [LauncherDocument(path: "/Users/a/Pré.txt", name: "Pré.txt", lastUsed: now)]
    #expect(
      LauncherIndex.search("pr", apps: apps, documents: documents).apps.map(\.name) == ["Promemoria", "Anteprima"])
    #expect(LauncherIndex.search("pre", apps: apps, documents: documents).documents.map(\.name) == ["Pré.txt"])
    #expect(LauncherIndex.search("  ", apps: apps, documents: documents).apps.isEmpty)
    let many = LauncherIndex.search("a", apps: apps, documents: documents, limit: 3)
    #expect(many.apps.count == 3)
    #expect(many.documents.isEmpty)
  }

  @Test("pins toggle; workspaces get free names, rename and go; old saves read")
  func saved() throws {
    var saved = LauncherSaved()
    saved.togglePin("/Applications/Safari.app")
    saved.togglePin("/Users/a/Desktop")
    saved.togglePin("/Applications/Safari.app")
    #expect(saved.pinned == ["/Users/a/Desktop"])
    #expect(saved.addWorkspace(apps: []) == nil)
    let added = [
      saved.addWorkspace(apps: ["/Applications/Mail.app"]), saved.addWorkspace(apps: ["/Applications/Notes.app"]),
    ]
    let first = try #require(added[0])
    let second = try #require(added[1])
    #expect([first.name, second.name] == ["Workspace 1", "Workspace 2"])
    saved.renameWorkspace(first.id, to: "  Study  ")
    saved.renameWorkspace(second.id, to: "   ")
    #expect(saved.workspaces.map(\.name) == ["Study", "Workspace 2"])
    saved.removeWorkspace(first.id)
    #expect(saved.addWorkspace(apps: ["/Applications/X.app"])?.name == "Workspace 3")
    let decoded = try JSONDecoder().decode(LauncherSaved.self, from: JSONEncoder().encode(saved))
    #expect(decoded == saved)
    #expect(try JSONDecoder().decode(LauncherSaved.self, from: Data("{}".utf8)) == LauncherSaved())
  }

  @Test("a left island saved before the launcher gets it as its first page, once")
  func migration() {
    var old = WidgetGrid(columns: 2, rows: 5)
    old.add("island.media", size: .wide)
    old.add("clipboard.history", size: .large)
    let grid = IslandsLayout.addingLauncher(to: old)
    #expect(grid.pages.count == 2)
    #expect(grid.pages[0].map(\.widgetID) == [IslandsLayout.launcherID])
    #expect(grid.pages[1] == old.pages[0])
    #expect(IslandsLayout.addingLauncher(to: grid) == grid)
    #expect(IslandsLayout.addingLauncher(to: WidgetGrid(columns: 2, rows: 5)).pages.count == 1)
  }
}
