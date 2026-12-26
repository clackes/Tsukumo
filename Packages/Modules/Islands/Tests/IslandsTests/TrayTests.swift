// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

/// NotchNook's File Tray in the edge islands.
@Suite("Tray")
@MainActor
struct TrayTests {
  private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tsk-tray-\(UUID().uuidString)")

  private func file(_ name: String) throws -> URL {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent(name)
    try Data(name.utf8).write(to: url)
    return url
  }

  @Test("files join once each and are kept across launches")
  func keeps() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = folder.appendingPathComponent("tray.plist")
    let first = try file("a.txt")
    let second = try file("b.txt")
    let model = TrayModel(url: store)
    model.add([first, second, first])
    #expect(model.items.map(\.url.lastPathComponent) == ["a.txt", "b.txt"])
    let again = TrayModel(url: store)
    #expect(again.items.map(\.url.lastPathComponent) == ["a.txt", "b.txt"])
    again.remove(again.items[0].id)
    #expect(TrayModel(url: store).items.map(\.url.lastPathComponent) == ["b.txt"])
    again.clear()
    #expect(TrayModel(url: store).items.isEmpty)
  }

  @Test("a file deleted meanwhile leaves the tray")
  func missing() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = folder.appendingPathComponent("tray.plist")
    let gone = try file("gone.txt")
    let kept = try file("kept.txt")
    let model = TrayModel(url: store)
    model.add([gone, kept])
    try FileManager.default.removeItem(at: gone)
    model.dropMissing()
    #expect(model.items.map(\.url.lastPathComponent) == ["kept.txt"])
  }

  @Test("the oldest go beyond the limit")
  func limit() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let model = TrayModel(url: folder.appendingPathComponent("tray.plist"))
    let urls = try (0..<(TrayModel.limit + 2)).map { try file("f\($0).txt") }
    model.add(urls)
    #expect(model.items.count == TrayModel.limit)
    #expect(model.items.first?.url.lastPathComponent == "f2.txt")
  }
}
