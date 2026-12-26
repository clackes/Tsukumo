// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Carbon.HIToolbox
import CoreGraphics
import Foundation
import Testing

@testable import Snippets

@Suite("Snippets")
struct SnippetsTests {
  private func type(_ text: String, into buffer: inout TypedBuffer) -> UUID? {
    var match: UUID?
    for character in text { match = buffer.feed(.characters(String(character))) ?? match }
    return match
  }

  @Test("a trigger fires when its last character is typed, inside other text too")
  func fires() {
    let mail = Snippet(trigger: ";mail", text: "me@example.com")
    var buffer = TypedBuffer()
    buffer.setSnippets([mail, Snippet(trigger: "x", text: "too short")])
    #expect(type("write to ;mai", into: &buffer) == nil)
    #expect(buffer.feed(.characters("l")) == mail.id)
    #expect(buffer.text.isEmpty)
    #expect(type("x", into: &buffer) == nil)
  }

  @Test("delete takes a character back; a click or arrow forgets everything")
  func editing() {
    let mail = Snippet(trigger: ";mail", text: "me@example.com")
    var buffer = TypedBuffer()
    buffer.setSnippets([mail])
    _ = type(";maix", into: &buffer)
    _ = buffer.feed(.delete)
    #expect(buffer.feed(.characters("l")) == mail.id)
    _ = type(";ma", into: &buffer)
    _ = buffer.feed(.reset)
    #expect(type("il", into: &buffer) == nil)
  }

  @Test("the buffer never holds more than the longest trigger, and nothing while paused")
  func bounded() {
    var buffer = TypedBuffer()
    buffer.setSnippets([Snippet(trigger: ";ab", text: "")])
    _ = type("a long sentence typed by someone", into: &buffer)
    #expect(buffer.text.count <= 3)
    buffer.isPaused = true
    #expect(type(";ab", into: &buffer) == nil)
    #expect(buffer.text.isEmpty)
  }

  @Test("triggers need two characters and no spaces")
  func validity() {
    #expect(Snippet.isValidTrigger(";d"))
    #expect(!Snippet.isValidTrigger(";"))
    #expect(!Snippet.isValidTrigger("a b"))
  }

  @Test("date and time variables are filled in")
  func variables() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let locale = Locale(identifier: "en_US")
    let date = now.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
    #expect(Snippet.expand("Today: {{date}}", now: now, locale: locale) == "Today: \(date)")
    #expect(Snippet.expand("plain text", now: now, locale: locale) == "plain text")
    #expect(!Snippet.expand("{{datetime}}", now: now, locale: locale).contains("{{"))
  }

  @Test("⌘ and ⌃ chords reset, delete deletes, Tsukumo's own typing is ignored")
  func keys() throws {
    let command = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true))
    command.flags = .maskCommand
    #expect(SnippetCore.key(type: .keyDown, event: command) == .reset)
    let delete = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Delete), keyDown: true))
    #expect(SnippetCore.key(type: .keyDown, event: delete) == .delete)
    #expect(SnippetCore.key(type: .leftMouseDown, event: delete) == .reset)
    let core = SnippetCore()
    core.setSnippets([Snippet(trigger: ";a", text: "")])
    let own = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_A), keyDown: true))
    own.setIntegerValueField(.eventSourceUserData, value: SnippetCore.ownEventMark)
    #expect(core.handle(.keyDown, own) == nil)
  }
}
