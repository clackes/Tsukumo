// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Clipboard

@Suite("Clipboard search")
@MainActor
struct ClipboardSearchTests {
  private func filled() throws -> ClipboardHistory {
    let history = ClipboardHistory()
    history.add(.text("Città di Milano\nseconda riga"))
    history.add(.link(try #require(URL(string: "https://example.com/menu"))))
    history.add(.files([URL(fileURLWithPath: "/Users/me/Projects/Report.pdf")]))
    history.add(.color(red: 1, green: 0, blue: 0, alpha: 1))
    history.add(.text("shopping list"))
    return history
  }

  @Test("an empty or blank query finds everything, newest first")
  func blank() throws {
    let history = try filled()
    #expect(history.entries(matching: "").count == 5)
    #expect(history.entries(matching: "  ").map(\.id) == history.entries.map(\.id))
  }

  @Test("text matches ignoring case and accents, on every line")
  func text() throws {
    let history = try filled()
    #expect(history.entries(matching: "citta").map(\.preview) == ["Città di Milano seconda riga"])
    #expect(history.entries(matching: "SECONDA").count == 1)
    #expect(history.entries(matching: "nowhere").isEmpty)
  }

  @Test("links, colours and files match on what the list shows; files on their whole path")
  func others() throws {
    let history = try filled()
    #expect(history.entries(matching: "example.com").map(\.kind) == [.link])
    #expect(history.entries(matching: "#ff0000").map(\.kind) == [.color])
    #expect(history.entries(matching: "Projects").map(\.kind) == [.file])
    #expect(history.entries(matching: "report").map(\.kind) == [.file])
  }

  @Test("a kind keeps to its copies, and the query applies within it")
  func kinds() throws {
    let history = try filled()
    #expect(history.kinds == [.text, .link, .file, .color])
    #expect(
      history.entries(matching: "", kind: .text).map(\.preview) == ["shopping list", "Città di Milano seconda riga"])
    #expect(history.entries(matching: "list", kind: .text).count == 1)
    #expect(history.entries(matching: "list", kind: .link).isEmpty)
    #expect(history.entries(matching: "", kind: .image).isEmpty)
    history.clear()
    #expect(history.kinds.isEmpty)
  }
}
