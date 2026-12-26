// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import DesignSystem

/// DockFix's clock options for the clock in the Dock.
@Suite("Dock clock options")
struct DockClockStyleTests {
  private let date: Date = {
    var parts = DateComponents()
    (parts.year, parts.month, parts.day, parts.hour, parts.minute, parts.second) = (2026, 12, 24, 9, 5, 7)
    return Calendar(identifier: .gregorian).date(from: parts) ?? Date()
  }()
  private let europe = Locale(identifier: "en_GB")

  @Test("hours as the locale counts them, with a leading zero and seconds when asked")
  func time() {
    var style = DockClockStyle()
    #expect(style.time(date, locale: europe) == "9:05")
    #expect(!style.time(date, locale: Locale(identifier: "en_US")).hasPrefix("0"))
    style.leadingZero = true
    #expect(style.time(date, locale: europe) == "09:05")
    #expect(style.time(date, locale: Locale(identifier: "en_US")).hasPrefix("09:05"))
    style.seconds = true
    #expect(style.time(date, locale: europe) == "09:05:07")
  }

  @Test("each second only when seconds show or the colon blinks; lit on even seconds")
  func ticking() {
    var style = DockClockStyle()
    #expect(!style.ticksEverySecond)
    #expect(style.colonLit(at: Date(timeIntervalSinceReferenceDate: 1)))
    style.blinkColon = true
    #expect(style.ticksEverySecond)
    #expect(style.colonLit(at: Date(timeIntervalSinceReferenceDate: 10.4)))
    #expect(!style.colonLit(at: Date(timeIntervalSinceReferenceDate: 11.2)))
  }

  @Test("missing and unknown values keep the defaults")
  func decoding() throws {
    let empty = try JSONDecoder().decode(DockClockStyle.self, from: Data("{}".utf8))
    #expect(empty == DockClockStyle())
    let odd = try JSONDecoder().decode(DockClockStyle.self, from: Data(#"{"face": "word", "seconds": true}"#.utf8))
    #expect(odd.face == .digital)
    #expect(odd.dateStyle == .weekdayDay)
    #expect(odd.seconds)
    var style = DockClockStyle()
    style.face = .dotMatrix
    style.textSize = .large
    let data = try JSONEncoder().encode(style)
    #expect(try JSONDecoder().decode(DockClockStyle.self, from: data) == style)
  }
}
