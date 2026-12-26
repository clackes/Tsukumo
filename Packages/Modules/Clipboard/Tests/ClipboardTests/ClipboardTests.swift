// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import Testing

@testable import Clipboard

@Suite("Clipboard")
@MainActor
struct ClipboardTests {
  /// A private pasteboard: no alerts and nothing taken from the user's clipboard.
  private func pasteboard() -> NSPasteboard {
    NSPasteboard(name: NSPasteboard.Name("dev.tsukumo.tests.\(UUID().uuidString)"))
  }

  @Test("a copy already in the list moves to the top; the list keeps its limit")
  func history() {
    let history = ClipboardHistory(limit: 3)
    for text in ["a", "b", "c", "d"] { history.add(.text(text)) }
    #expect(history.entries.map(\.preview) == ["d", "c", "b"])
    history.add(.text("b"))
    #expect(history.entries.map(\.preview) == ["b", "d", "c"])
  }

  @Test("text, a lone link, files and colours are told apart")
  func reading() throws {
    let board = pasteboard()
    board.clearContents()
    board.setString("hello\nworld", forType: .string)
    #expect(ClipboardReader.read(board) == .text("hello\nworld"))
    board.clearContents()
    board.setString(" https://example.com/a ", forType: .string)
    #expect(ClipboardReader.read(board) == .link(try #require(URL(string: "https://example.com/a"))))
    board.clearContents()
    board.setString("see https://example.com", forType: .string)
    #expect(ClipboardReader.read(board) == .text("see https://example.com"))
    let file = URL(fileURLWithPath: "/tmp/a.txt")
    board.clearContents()
    board.writeObjects([file as NSURL])
    #expect(ClipboardReader.read(board) == .files([file]))
    board.clearContents()
    board.writeObjects([NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)])
    #expect(ClipboardReader.read(board).map { ClipboardEntry(content: $0).preview } == "#FF0000")
  }

  @Test("secrets marked by password managers, and copies from Passwords, are skipped")
  func secrets() {
    let board = pasteboard()
    board.clearContents()
    board.declareTypes([.string, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")], owner: nil)
    board.setString("hunter2", forType: .string)
    #expect(ClipboardReader.read(board) == nil)
    board.clearContents()
    board.setString("hunter2", forType: .string)
    #expect(ClipboardReader.read(board, frontmostApp: "com.apple.Passwords") == nil)
    #expect(ClipboardReader.read(board, frontmostApp: "com.apple.Safari") == .text("hunter2"))
  }

  @Test("what is written back reads the same")
  func roundTrip() throws {
    let board = pasteboard()
    let contents: [ClipboardEntry.Content] = [
      .text("x"), .link(try #require(URL(string: "https://tsukumo.app"))), .files([URL(fileURLWithPath: "/tmp")]),
    ]
    for content in contents {
      ClipboardReader.write(content, to: board)
      #expect(ClipboardReader.read(board) == content)
    }
  }

  @Test("blank copies are ignored")
  func blank() {
    let board = pasteboard()
    board.clearContents()
    board.setString("  \n ", forType: .string)
    #expect(ClipboardReader.read(board) == nil)
  }

  @Test("a snapshot puts back every item and type, formatting included")
  func snapshot() throws {
    let board = pasteboard()
    board.clearContents()
    let item = NSPasteboardItem()
    item.setString("bold", forType: .string)
    item.setData(Data("{\\rtf1 {\\b bold}}".utf8), forType: .rtf)
    board.writeObjects([item])
    let snapshot = PasteboardSnapshot(board)
    board.clearContents()
    board.setString("plain", forType: .string)
    snapshot.restore(to: board)
    #expect(PasteboardSnapshot(board) == snapshot)
    #expect(board.string(forType: .string) == "bold")
    #expect(board.data(forType: .rtf) != nil)
  }
}
