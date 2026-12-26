// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Carbon.HIToolbox
import Synchronization

/// What the keyboard tap knows: the snippets' triggers and the last few characters
/// typed. Nothing leaves memory and nothing is kept longer than the longest trigger.
final class SnippetCore: Sendable {
  /// Marks Tsukumo's own typing so the tap never reads it back.
  static let ownEventMark: Int64 = 0x5453_4B53
  private let buffer = Mutex(TypedBuffer())

  func setSnippets(_ snippets: [Snippet]) {
    buffer.withLock { $0.setSnippets(snippets) }
  }

  /// A new app in front: what was typed before does not count, and Tsukumo's own
  /// windows never expand.
  func frontmostChanged(isTsukumo: Bool) {
    buffer.withLock {
      _ = $0.feed(.reset)
      $0.isPaused = isTsukumo
    }
  }

  /// Called on the tap thread; answers the snippet to expand, if a trigger was completed.
  func handle(_ type: CGEventType, _ event: CGEvent) -> UUID? {
    guard event.getIntegerValueField(.eventSourceUserData) != Self.ownEventMark else { return nil }
    let key = Self.key(type: type, event: event)
    return buffer.withLock { $0.isEmpty ? nil : $0.feed(key) }
  }

  private static let resetKeys: Set<Int64> = [
    Int64(kVK_Return), Int64(kVK_Tab), Int64(kVK_Escape), Int64(kVK_ForwardDelete), Int64(kVK_LeftArrow),
    Int64(kVK_RightArrow), Int64(kVK_UpArrow), Int64(kVK_DownArrow), Int64(kVK_Home), Int64(kVK_End),
    Int64(kVK_PageUp), Int64(kVK_PageDown), Int64(kVK_ANSI_KeypadEnter),
  ]

  static func key(type: CGEventType, event: CGEvent) -> TypedBuffer.Key {
    guard type == .keyDown else { return .reset }
    if !event.flags.isDisjoint(with: [.maskCommand, .maskControl]) { return .reset }
    let code = event.getIntegerValueField(.keyboardEventKeycode)
    if code == Int64(kVK_Delete) { return .delete }
    if resetKeys.contains(code) { return .reset }
    var length = 0
    var units = [UniChar](repeating: 0, count: 8)
    event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
    let characters = String(utf16CodeUnits: units, count: length)
    return characters.isEmpty || characters.unicodeScalars.contains(where: { $0.value < 0x20 })
      ? .reset : .characters(characters)
  }
}

/// Types a snippet in place of its trigger: backspaces, then the text as Unicode key
/// events (no clipboard involved), all marked as Tsukumo's own. Never types into a
/// secure field (password entry turns on secure input).
@MainActor
enum SnippetTyper {
  static func replace(triggerLength: Int, with text: String) async {
    // Let the key that completed the trigger arrive, and wait for ⌘/⌃/⌥ to be let go.
    for _ in 0..<60 {
      try? await Task.sleep(for: .milliseconds(15))
      let held = CGEventSource.flagsState(.hidSystemState)
      if held.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate]) { break }
    }
    guard !IsSecureEventInputEnabled(), let source = CGEventSource(stateID: .privateState) else { return }
    source.userData = SnippetCore.ownEventMark
    for _ in 0..<triggerLength { post(source, key: CGKeyCode(kVK_Delete)) }
    for (index, line) in text.components(separatedBy: "\n").enumerated() {
      if index > 0 { post(source, key: CGKeyCode(kVK_Return)) }
      typeLine(line, source: source)
    }
  }

  private static func typeLine(_ line: String, source: CGEventSource) {
    let units = Array(line.utf16)
    var start = 0
    // Key events carry at most 20 UTF-16 units; 16 keeps surrogate pairs together.
    while start < units.count {
      var end = min(start + 16, units.count)
      if end < units.count, UTF16.isLeadSurrogate(units[end - 1]) { end -= 1 }
      let chunk = Array(units[start..<end])
      for down in [true, false] {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
        event.flags = []
        event.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
        event.post(tap: .cghidEventTap)
      }
      start = end
    }
  }

  private static func post(_ source: CGEventSource, key: CGKeyCode) {
    for down in [true, false] {
      guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
      event.flags = []
      event.post(tap: .cghidEventTap)
    }
  }
}
