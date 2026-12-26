// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import Testing

@testable import Clipboard

@Suite("Clipboard history options")
@MainActor
struct ClipboardHistoryOptionsTests {
  private func pasteboard() -> NSPasteboard {
    NSPasteboard(name: NSPasteboard.Name("dev.tsukumo.tests.\(UUID().uuidString)"))
  }

  private func image(_ bytes: Int, _ tag: UInt8) -> ClipboardEntry.Content {
    .image(Data(repeating: tag, count: bytes), type: "public.png")
  }

  @Test("a smaller limit drops the oldest copies at once, a larger one keeps more")
  func limit() {
    let history = ClipboardHistory(limit: 5)
    for text in ["a", "b", "c", "d", "e"] { history.add(.text(text)) }
    history.limit = 2
    #expect(history.entries.map(\.preview) == ["e", "d"])
    history.limit = 3
    history.add(.text("f"))
    history.add(.text("g"))
    #expect(history.entries.map(\.preview) == ["g", "f", "e"])
    history.limit = 0
    #expect(history.limit == 1)
    #expect(history.entries.map(\.preview) == ["g"])
  }

  @Test("every size on offer is a limit the history takes as it is")
  func sizes() {
    let history = ClipboardHistory()
    for size in ClipboardOptions.HistorySize.allCases {
      history.limit = size.rawValue
      #expect(history.limit == size.rawValue)
    }
    #expect(ClipboardOptions.HistorySize.allCases.map(\.rawValue) == [10, 30, 50, 100, 200])
  }

  @Test("past the image budget the oldest images go, never the newest copy or the text")
  func imageBudget() {
    let history = ClipboardHistory(limit: 50, imageBudget: 100)
    history.add(image(40, 1))
    history.add(.text("note"))
    history.add(image(40, 2))
    #expect(history.entries.count == 3)
    history.add(image(40, 3))
    #expect(history.entries.count == 3)
    #expect(history.imageBytes == 80)
    #expect(!history.entries.contains { $0.content == image(40, 1) })
    #expect(history.entries.contains { $0.content == .text("note") })
    history.add(image(300, 4))
    #expect(history.entries.first?.content == image(300, 4))
    #expect(history.entries.map(\.preview) == ["Image", "note"])
  }

  @Test("copies older than the chosen time go; a copy made again counts from then")
  func retention() {
    let now = Date(timeIntervalSinceReferenceDate: 1_000_000)
    let history = ClipboardHistory()
    history.add(.text("old"), date: now.addingTimeInterval(-7200))
    history.add(.text("recent"), date: now.addingTimeInterval(-600))
    history.add(.text("again"), date: now.addingTimeInterval(-5000))
    history.add(.text("again"), date: now)
    let cutoff = ClipboardOptions.Retention.hour.cutoff(now: now)
    #expect(cutoff == now.addingTimeInterval(-3600))
    if let cutoff { history.removeCopies(before: cutoff) }
    #expect(history.entries.map(\.preview) == ["again", "recent"])
    #expect(ClipboardOptions.Retention.untilQuit.cutoff(now: now) == nil)
    history.removeCopies(before: now.addingTimeInterval(1))
    #expect(history.entries.isEmpty)
  }

  @Test("an app the user ignores is skipped like Passwords; others are read")
  func ignoredApps() {
    let board = pasteboard()
    board.clearContents()
    board.setString("secret", forType: .string)
    let ignored: Set<String> = ["com.example.vault"]
    #expect(ClipboardReader.read(board, frontmostApp: "com.example.vault", ignoredApps: ignored) == nil)
    #expect(ClipboardReader.read(board, frontmostApp: "com.apple.Passwords", ignoredApps: ignored) == nil)
    #expect(ClipboardReader.read(board, frontmostApp: "com.apple.Notes", ignoredApps: ignored) == .text("secret"))
  }

  @Test("an app is added once, never one that is always ignored")
  func adding() {
    var list = ClipboardApps.adding("com.example.a", to: [])
    list = ClipboardApps.adding("com.example.a", to: list)
    list = ClipboardApps.adding("com.apple.Passwords", to: list)
    list = ClipboardApps.adding("com.example.b", to: list)
    #expect(list == ["com.example.a", "com.example.b"])
  }

  @Test("an app picked on disk gives its identifier and name; an unknown one shows its identifier")
  func naming() {
    let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
    #expect(ClipboardApps.bundleID(of: calculator) == "com.apple.calculator")
    #expect(!ClipboardApps.name(of: "com.apple.calculator").hasSuffix(".app"))
    #expect(ClipboardApps.icon(of: "com.apple.calculator") != nil)
    #expect(ClipboardApps.name(of: "com.example.missing") == "com.example.missing")
    #expect(ClipboardApps.icon(of: "com.example.missing") == nil)
  }
}
