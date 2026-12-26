// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

@Suite("Clock faces")
struct ClockFacesTests {
  @Test("words by five minutes: o'clock, past, half, to the next hour")
  func words() {
    let lines = { (hour: Int, minute: Int) in ClockFaces.words(hour: hour, minute: minute).lines }
    #expect(lines(10, 0) == ["ten", "o'clock"])
    #expect(lines(22, 4) == ["ten", "o'clock"])
    #expect(lines(14, 12) == ["ten", "past", "two"])
    #expect(lines(14, 15) == ["quarter", "past", "two"])
    #expect(lines(14, 34) == ["half", "past", "two"])
    #expect(lines(14, 35) == ["twenty-five", "to", "three"])
    #expect(lines(11, 45) == ["quarter", "to", "twelve"])
    #expect(lines(23, 59) == ["five", "to", "twelve"])
    #expect(lines(0, 20) == ["twenty", "past", "twelve"])
    // The hour's line, for the orange: first before "o'clock", last otherwise.
    #expect(ClockFaces.words(hour: 10, minute: 0).hour == 0)
    #expect(ClockFaces.words(hour: 14, minute: 40).hour == 2)
  }

  @Test("every digit has seven rows of five dots; the colon is one column")
  func glyphs() {
    for character in "0123456789:" {
      let rows = ClockFaces.glyph(character)
      #expect(rows.count == 7)
      #expect(rows.allSatisfy { $0 < 0x20 })
      #expect(rows.contains { $0 != 0 })
    }
    #expect(ClockFaces.glyph("x") == [UInt8](repeating: 0, count: 7))
    // "1:" is five columns, a gap, one column for the colon.
    let dots = ClockFaces.dots(for: "1:")
    #expect(dots.count == 7)
    #expect(dots.allSatisfy { $0.count == 7 })
    // The 1's stem is its middle column, lit from top to bottom.
    #expect(dots[2] == [true, true, true, true, true, true, true])
    #expect(dots[5] == [Bool](repeating: false, count: 7))
    #expect(dots[6] == [false, true, true, false, true, true, false])
  }

  @Test("hours as the locale counts them, always two digits")
  func digits() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 21, minute: 5)) ?? Date()
    #expect(ClockFaces.digits(date, locale: Locale(identifier: "it_IT")) == ("21", "05"))
    #expect(ClockFaces.digits(date, locale: Locale(identifier: "en_US")) == ("09", "05"))
  }
}
