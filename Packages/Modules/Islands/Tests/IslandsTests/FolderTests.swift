// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

@Suite("Folder widget")
struct FolderTests {
  private func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("tsukumo-folder-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  @Test("a taken name gets a number, as in the Finder, ignoring case")
  func freeName() {
    #expect(FolderModel.freeName(for: "Report.pdf", existing: []) == "Report.pdf")
    #expect(FolderModel.freeName(for: "Report.pdf", existing: ["report.PDF"]) == "Report 2.pdf")
    #expect(FolderModel.freeName(for: "Report.pdf", existing: ["Report.pdf", "Report 2.pdf"]) == "Report 3.pdf")
    #expect(FolderModel.freeName(for: "Notes", existing: ["Notes"]) == "Notes 2")
  }

  @Test("newest first, ties by name, at most the limit")
  func ordering() {
    let folder = URL(fileURLWithPath: "/tmp/x")
    let day = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let items = [
      FolderModel.Item(url: folder.appendingPathComponent("b.txt"), date: day),
      FolderModel.Item(url: folder.appendingPathComponent("old.txt"), date: day.addingTimeInterval(-60)),
      FolderModel.Item(url: folder.appendingPathComponent("a.txt"), date: day),
      FolderModel.Item(url: folder.appendingPathComponent("new.txt"), date: day.addingTimeInterval(60)),
    ]
    #expect(FolderModel.newest(items, limit: 3).map(\.name) == ["new.txt", "a.txt", "b.txt"])
  }

  @Test("copying in never overwrites, skips the folder's own files and hidden files stay out")
  func copyIn() throws {
    let source = try temporaryFolder()
    let folder = try temporaryFolder()
    defer {
      try? FileManager.default.removeItem(at: source)
      try? FileManager.default.removeItem(at: folder)
    }
    let file = source.appendingPathComponent("photo.jpg")
    try Data("new".utf8).write(to: file)
    try Data("old".utf8).write(to: folder.appendingPathComponent("photo.jpg"))
    try Data().write(to: folder.appendingPathComponent(".DS_Store"))
    let own = folder.appendingPathComponent("photo.jpg")

    #expect(FolderModel.copy([file, own], into: folder))
    #expect(try String(contentsOf: own, encoding: .utf8) == "old")
    #expect(try String(contentsOf: folder.appendingPathComponent("photo 2.jpg"), encoding: .utf8) == "new")
    let names = Set(FolderModel.newest(in: folder, limit: 10).map(\.name))
    #expect(names == ["photo.jpg", "photo 2.jpg"])
  }

  @Test("a missing folder reads as empty and a failed copy is reported")
  func missingFolder() {
    let missing = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")
    #expect(FolderModel.newest(in: missing, limit: 5).isEmpty)
    #expect(!FolderModel.copy([URL(fileURLWithPath: "/etc/hosts")], into: missing))
  }
}
