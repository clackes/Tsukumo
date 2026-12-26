// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Carbon.HIToolbox

/// Everything on the pasteboard, item by item and type by type, to put back later.
struct PasteboardSnapshot: Equatable {
  let items: [[NSPasteboard.PasteboardType: Data]]

  @MainActor
  init(_ pasteboard: NSPasteboard) {
    items = (pasteboard.pasteboardItems ?? []).map { item in
      Dictionary(uniqueKeysWithValues: item.types.compactMap { type in item.data(forType: type).map { (type, $0) } })
    }
  }

  @MainActor
  func restore(to pasteboard: NSPasteboard) {
    pasteboard.clearContents()
    let restored = items.map { types -> NSPasteboardItem in
      let item = NSPasteboardItem()
      for (type, data) in types { item.setData(data, forType: type) }
      return item
    }
    pasteboard.writeObjects(restored)
  }
}

/// "Paste as plain text" (from the Vorssaint inventory): the copy's text without its
/// formatting goes into the front app with ⌘V, then the clipboard gets its original
/// contents back, formatting included. Posting ⌘V needs Accessibility.
@MainActor
enum PlainPaste {
  /// Answers false when there was nothing to paste or no permission (the caller beeps).
  static func paste(from pasteboard: NSPasteboard, onWrite: (Int) -> Void) async -> Bool {
    guard AXIsProcessTrusted(), let text = pasteboard.string(forType: .string) else { return false }
    let snapshot = PasteboardSnapshot(pasteboard)
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
    onWrite(pasteboard.changeCount)
    let written = pasteboard.changeCount
    // The shortcut's own keys (⌥⇧⌘…) must be let go, or the app would get ⌥⇧⌘V.
    for _ in 0..<70 {
      let held = CGEventSource.flagsState(.hidSystemState)
      if held.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate, .maskShift]) { break }
      try? await Task.sleep(for: .milliseconds(15))
    }
    postCommandV()
    // Give the app time to read the plain text, then put the original back unless
    // something else was copied meanwhile.
    try? await Task.sleep(for: .milliseconds(600))
    if pasteboard.changeCount == written {
      snapshot.restore(to: pasteboard)
      onWrite(pasteboard.changeCount)
    }
    return true
  }

  private static func postCommandV() {
    let source = CGEventSource(stateID: .privateState)
    for down in [true, false] {
      guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
      else { continue }
      event.flags = .maskCommand
      event.post(tap: .cghidEventTap)
    }
  }
}
