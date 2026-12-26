// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Clipboard

@Suite("Clipboard source apps")
@MainActor
struct ClipboardSourceAppTests {
  @Test("a copy remembers the app it came from; copied again elsewhere, it takes the new one")
  func source() {
    let history = ClipboardHistory()
    history.add(.text("a"), from: "com.apple.Safari")
    history.add(.text("b"), from: "com.apple.Notes")
    #expect(history.entries.map(\.sourceApp) == ["com.apple.Notes", "com.apple.Safari"])
    history.add(.text("a"), from: "com.apple.TextEdit")
    #expect(history.entries.first?.preview == "a")
    #expect(history.entries.first?.sourceApp == "com.apple.TextEdit")
  }

  @Test("copied again from Tsukumo, a copy keeps the app it came from")
  func recopy() {
    let history = ClipboardHistory()
    history.add(.text("a"), from: "com.apple.Safari")
    history.add(.text("b"))
    history.add(.text("a"))
    #expect(history.entries.first?.sourceApp == "com.apple.Safari")
    #expect(history.entries.last?.sourceApp == nil)
  }

  @Test("names and icons are looked up once and stay the same")
  func cache() {
    let first = ClipboardApps.name(of: "com.apple.calculator")
    #expect(ClipboardApps.name(of: "com.apple.calculator") == first)
    let icon = ClipboardApps.icon(of: "com.apple.calculator")
    #expect(icon != nil)
    #expect(ClipboardApps.icon(of: "com.apple.calculator") === icon)
  }
}
