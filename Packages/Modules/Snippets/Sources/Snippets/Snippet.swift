// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// A text snippet: typing `trigger` replaces it with `text`.
struct Snippet: Codable, Identifiable, Equatable, Sendable {
  var id = UUID()
  var trigger: String
  var text: String

  /// A trigger is at least two characters with no spaces, so ordinary words and
  /// single keys never fire by accident.
  static func isValidTrigger(_ trigger: String) -> Bool {
    trigger.count >= 2 && !trigger.contains(where: \.isWhitespace)
  }

  /// `{{date}}`, `{{time}}` and `{{datetime}}` filled in at the moment of use.
  static func expand(_ text: String, now: Date = Date(), locale: Locale = .current) -> String {
    guard text.contains("{{") else { return text }
    let date = now.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
    let time = now.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
    return
      text
      .replacingOccurrences(of: "{{datetime}}", with: "\(date) \(time)")
      .replacingOccurrences(of: "{{date}}", with: date)
      .replacingOccurrences(of: "{{time}}", with: time)
  }
}

/// The last characters typed, as long as the longest trigger and no longer, and the
/// trigger they end with. Pure: the tap feeds it keys, tests feed it strings.
struct TypedBuffer: Sendable {
  enum Key: Equatable, Sendable {
    /// Characters a key produced (shift and option included: `@` is ⌥ò on Italian keyboards).
    case characters(String)
    case delete
    /// Anything that moves the caret or leaves the text: arrows, return, a click, ⌘ or ⌃ chords.
    case reset
  }

  private(set) var text = ""
  /// While Tsukumo itself is in front (editing snippets in Settings), nothing fires.
  var isPaused = false
  private var triggers: [String: UUID] = [:]
  private var maxLength = 0

  mutating func setSnippets(_ snippets: [Snippet]) {
    triggers = [:]
    for snippet in snippets where Snippet.isValidTrigger(snippet.trigger) {
      triggers[snippet.trigger] = triggers[snippet.trigger] ?? snippet.id
    }
    maxLength = triggers.keys.map(\.count).max() ?? 0
    text = ""
  }

  var isEmpty: Bool { triggers.isEmpty }

  /// Feeds one key; answers the snippet whose trigger was just completed.
  mutating func feed(_ key: Key) -> UUID? {
    switch key {
    case .reset:
      text = ""
      return nil
    case .delete:
      if !text.isEmpty { text.removeLast() }
      return nil
    case .characters(let characters):
      guard maxLength > 0, !isPaused else {
        text = ""
        return nil
      }
      text += characters
      if text.count > maxLength { text = String(text.suffix(maxLength)) }
      guard let match = triggers.first(where: { text.hasSuffix($0.key) }) else { return nil }
      text = ""
      return match.value
    }
  }
}
