// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

@Suite("Apple Shortcuts and Claude widgets")
@MainActor
struct ConnectedWidgetsTests {
  private static let first = "034AD339-2027-4B6E-9C0D-0A1B2C3D4E5F"
  private static let second = "0AC41522-D808-4B6E-9C0D-0A1B2C3D4E5F"

  private func wait(_ isDone: () -> Bool) async throws {
    for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
  }

  @Test("the list of shortcuts is read whatever the names hold")
  func shortcutsList() {
    let output =
      "Resize (small) (\(Self.first))\nCasa 🏠 (\(Self.second))\nnot a shortcut\nOdd (abc)\n (\(Self.first))\n"
    let list = RunnableShortcut.list(Data(output.utf8))
    #expect(list.map(\.name) == ["Resize (small)", "Casa 🏠"] && list.map(\.id) == [Self.first, Self.second])
  }

  @Test("chosen shortcuts are saved, follow a new name and go when deleted")
  func choosing() async {
    var output = "One (\(Self.first))\nTwo (\(Self.second))\n"
    let model = ShortcutsModel { _ in CommandRun.Outcome(status: 0, output: Data(output.utf8)) }
    var saved: [RunnableShortcut] = []
    model.onSave = { saved = $0 }
    await model.load()
    model.available?.forEach(model.toggle)
    #expect(saved.map(\.name) == ["One", "Two"])
    output = "Uno (\(Self.first))\n"
    await model.load()
    #expect(saved.map(\.name) == ["Uno"] && model.chosen == saved)
    // A reading that gives nothing is not every shortcut deleted.
    output = ""
    await model.load()
    #expect(model.chosen.count == 1)
    model.toggle(saved[0])
    #expect(saved.isEmpty)
  }

  @Test("a run ends with its text, a tick or a failure; a second press stops it")
  func running() async throws {
    var outcome: CommandRun.Outcome? = CommandRun.Outcome(status: 0, output: Data(" 21° \n".utf8))
    var asked: [[String]] = []
    let model = ShortcutsModel {
      asked.append($0)
      return outcome
    }
    let shortcut = RunnableShortcut(id: Self.first, name: "One")
    model.run(shortcut)
    #expect(model.states[shortcut.id] == .running)
    try await wait { model.states[shortcut.id] != .running }
    #expect(model.states[shortcut.id] == .done("21°") && asked == [["run", Self.first]])
    outcome = CommandRun.Outcome(status: 1, output: Data())
    model.run(shortcut)
    try await wait { model.states[shortcut.id] != .running }
    #expect(model.states[shortcut.id] == .failed)
    model.run(shortcut)
    model.run(shortcut)
    #expect(model.states[shortcut.id] == nil)
    #expect(ShortcutsModel.text(Data()) == nil && ShortcutsModel.text(Data([0xFF, 0xD8, 0xFF])) == nil)
    #expect(ShortcutsModel.text(Data(#"{\rtf1\ansi Hello}"#.utf8)) == "Hello")
  }

  @Test("sessions: waiting first, missing fields allowed, anything else is no sessions")
  func sessions() async {
    let json = #"""
      [{"sessionId":"a","name":"Idle one","status":"idle","pid":12,"new":{"x":1}},
       {"sessionId":"b","cwd":"/Users/me/site","status":"busy"},
       {"id":"c","name":"","cwd":"/Users/me/app","state":"blocked","pid":"odd"},
       {"sessionId":"b"}, {"cwd":"/x"}]
      """#
    let list = ClaudeSession.list(Data(json.utf8))
    #expect(list.map(\.name) == ["app", "site", "Idle one"])
    #expect(list.map(\.activity) == [.waiting, .working, .idle] && list.map(\.pid) == [nil, nil, 12])
    for odd in ["", "{}", "error: unknown option", #"{"sessions":[]}"#, "[1]"] {
      #expect(ClaudeSession.list(Data(odd.utf8)).isEmpty)
    }
    let missing = ClaudeSessionsModel { nil }
    #expect(missing.sessions == nil)
    await missing.refresh()
    #expect(missing.sessions == [] && !missing.isReading)
  }

  @Test("the chat's link carries the text whole")
  func chatLink() throws {
    #expect(ClaudeChat.link(" \n")?.absoluteString == "claude://claude.ai/new")
    let text = "1+1=2 & più? #a/b"
    let link = try #require(ClaudeChat.link(text))
    #expect(link.absoluteString.hasPrefix("claude://claude.ai/new?q=1%2B1%3D2%20%26"))
    let parts = URLComponents(url: link, resolvingAgainstBaseURL: false)
    #expect(parts?.queryItems?.first?.value == text)
  }

  @Test("a command gives its output and status, is stopped at its limit, and may be missing")
  func command() async {
    let shell = URL(fileURLWithPath: "/bin/sh")
    let good = await CommandRun.run(shell, ["-c", "echo hi; exit 3"])
    #expect(good?.status == 3 && good?.output == Data("hi\n".utf8))
    let slow = await CommandRun.run(URL(fileURLWithPath: "/bin/sleep"), ["60"], limit: .milliseconds(100))
    #expect(slow.map { $0.status != 0 } == true)
    let missing = await CommandRun.run(URL(fileURLWithPath: "/nowhere"), [])
    #expect(missing == nil)
    #expect(ClaudeSessionsModel.parent(of: getpid()) == getppid())
  }
}
