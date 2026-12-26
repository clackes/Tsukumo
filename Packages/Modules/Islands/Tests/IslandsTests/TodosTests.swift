// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

/// NotchNook's to-dos: the list, kept in a file.
@Suite("To-dos")
@MainActor
struct TodosTests {
  private func url() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("tsukumo-todos-\(UUID().uuidString).json")
  }

  @Test("adding trims, skips blanks and cuts long titles")
  func adding() {
    let model = TodosModel(url: url())
    model.add("  Buy milk \n")
    model.add("   ")
    model.add(String(repeating: "x", count: 500))
    #expect(model.items.map(\.title.count) == [8, TodosModel.maxTitle])
    #expect(model.items.first?.title == "Buy milk")
    #expect(model.remaining == 2)
  }

  @Test("ticking, deleting and clearing the done ones")
  func ticking() throws {
    let model = TodosModel(url: url())
    model.add("One")
    model.add("Two")
    model.add("Three")
    let two = try #require(model.items.first { $0.title == "Two" })
    model.toggle(two.id)
    #expect(model.remaining == 2 && model.hasDone)
    model.toggle(two.id)
    #expect(!model.hasDone)
    model.toggle(two.id)
    model.clearDone()
    #expect(model.items.map(\.title) == ["One", "Three"])
    let one = try #require(model.items.first)
    model.remove(one.id)
    #expect(model.items.map(\.title) == ["Three"])
  }

  @Test("the list survives a restart; a damaged file reads as empty")
  func saving() throws {
    let file = url()
    let model = TodosModel(url: file)
    model.add("Call the dentist")
    model.toggle(try #require(model.items.first).id)
    model.flush()
    let again = TodosModel(url: file)
    #expect(again.items.map(\.title) == ["Call the dentist"])
    #expect(again.items.first?.isDone == true)
    try Data("not json".utf8).write(to: file)
    #expect(TodosModel(url: file).items.isEmpty)
    try? FileManager.default.removeItem(at: file)
  }
}
