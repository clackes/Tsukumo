// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Testing

@testable import Dock

/// Files dropped on the dock, folder grids and the phase 3 settings.
@Suite("Dock files and folders")
@MainActor
struct DockFilesTests {
  private func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      "tsukumo-dock-files-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  private func makeApp(in folder: URL, name: String, bundleID: String) throws -> URL {
    let app = folder.appendingPathComponent("\(name).app", isDirectory: true)
    let contents = app.appendingPathComponent("Contents", isDirectory: true)
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    try NSDictionary(dictionary: ["CFBundleIdentifier": bundleID, "CFBundlePackageType": "APPL"])
      .write(to: contents.appendingPathComponent("Info.plist"))
    return app
  }

  @Test("apps or one folder open a gap and become items; other files act on a tile")
  func dropKinds() throws {
    let root = try folder()
    let app = try makeApp(in: root, name: "Tool", bundleID: "test.tool")
    let other = try makeApp(in: root, name: "Other", bundleID: "test.other")
    let sub = root.appendingPathComponent("Projects", isDirectory: true)
    try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
    let file = root.appendingPathComponent("note.txt")
    try Data("hi".utf8).write(to: file)

    #expect(DockDrop.insertsItems([app, other]))
    #expect(DockDrop.insertsItems([sub]))
    #expect(!DockDrop.insertsItems([sub, sub]))
    #expect(!DockDrop.insertsItems([file]))
    #expect(!DockDrop.insertsItems([app, file]))
    #expect(!DockDrop.insertsItems([]))
    #expect(DockDrop.items(for: [app, sub]) == [.app("test.tool"), .folder(path: sub.path)])
    #expect(DockDrop.isVolume(URL(fileURLWithPath: "/")))
    #expect(!DockDrop.isVolume(sub))
  }

  @Test("a folder grid lists visible files by name, kind or date; a missing folder reads as nil")
  func folderContents() throws {
    let root = try folder()
    for name in ["b.txt", "a.txt", "z.txt", "d.png", "c.png", ".hidden"] {
      try Data(name.utf8).write(to: root.appendingPathComponent(name))
    }
    let byName = try #require(DockFolderContents.entries(of: root, sort: .name))
    #expect(byName.map(\.name) == ["a.txt", "b.txt", "c.png", "d.png", "z.txt"])
    let byKind = try #require(DockFolderContents.entries(of: root, sort: .kind))
    #expect(byKind.map(\.name) == ["a.txt", "b.txt", "z.txt", "c.png", "d.png"])
    #expect(DockFolderContents.entries(of: root.appendingPathComponent("gone"), sort: .name) == nil)
  }

  @Test("into a folder: a move on the same volume, a copy with Option, taken names left alone")
  func transfer() throws {
    let source = try folder()
    let target = try folder()
    let moved = source.appendingPathComponent("moved.txt")
    let copied = source.appendingPathComponent("copied.txt")
    let taken = source.appendingPathComponent("taken.txt")
    for url in [moved, copied, taken] { try Data("x".utf8).write(to: url) }
    try Data("old".utf8).write(to: target.appendingPathComponent("taken.txt"))

    DockModule.transfer([moved, taken], into: target, copies: false)
    DockModule.transfer([copied], into: target, copies: true)
    let manager = FileManager.default
    #expect(!manager.fileExists(atPath: moved.path))
    #expect(manager.fileExists(atPath: target.appendingPathComponent("moved.txt").path))
    #expect(manager.fileExists(atPath: copied.path))
    #expect(manager.fileExists(atPath: target.appendingPathComponent("copied.txt").path))
    #expect(manager.fileExists(atPath: taken.path))
    #expect(try String(contentsOf: target.appendingPathComponent("taken.txt"), encoding: .utf8) == "old")
  }

  @Test("click actions and folder orders read back; unknown values keep the defaults")
  func settings() throws {
    var settings = DockSettings()
    settings.optionClick = .minimize
    settings.folderSorts["/tmp/f"] = .dateModified
    let back = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(back.optionClick == .minimize)
    #expect(back.folderSorts["/tmp/f"] == .dateModified)
    #expect(back.commandClick == .showInFinder)
    let wild = try JSONDecoder().decode(
      DockSettings.self, from: Data(#"{"optionClick":"teleport","folderSorts":{"/a":"shuffle"}}"#.utf8))
    #expect(wild.optionClick == .hide)
    #expect(wild.folderSorts.isEmpty)
  }

  @Test("a click's own modifiers pick the action: ⌘ over ⌥ over ⇧, then whether the app is in front")
  func clickActions() {
    var settings = DockSettings()
    settings.frontAppClick = .minimize
    #expect(settings.clickAction(modifiers: [], appIsFront: false) == .bringForward)
    #expect(settings.clickAction(modifiers: [], appIsFront: true) == .minimize)
    #expect(settings.clickAction(modifiers: [.option], appIsFront: false) == .hide)
    #expect(settings.clickAction(modifiers: [.command, .option], appIsFront: true) == .showInFinder)
    #expect(settings.clickAction(modifiers: [.shift, .option], appIsFront: false) == .hide)
    #expect(settings.clickAction(modifiers: [.shift], appIsFront: true) == .bringForward)
    #expect(settings.clickAction(modifiers: [.control, .capsLock], appIsFront: false) == .bringForward)
  }
}
