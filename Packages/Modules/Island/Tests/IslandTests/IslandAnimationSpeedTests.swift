// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Island

/// NotchNook's animation speed for the island's opening and closing.
@Suite("Island animation speed")
@MainActor
struct IslandAnimationSpeedTests {
  @Test("standard by default; the slower ones stretch the springs")
  func factors() {
    #expect(IslandModel().animationSpeed == .standard)
    #expect(IslandAnimationSpeed.allCases.map(\.factor) == [1, 1.5, 2])
  }

  @Test("saved by name; an unknown one is not read")
  func coding() throws {
    let data = try JSONEncoder().encode(IslandAnimationSpeed.slowest)
    #expect(String(bytes: data, encoding: .utf8) == "\"slowest\"")
    #expect(try JSONDecoder().decode(IslandAnimationSpeed.self, from: data) == .slowest)
    #expect((try? JSONDecoder().decode(IslandAnimationSpeed.self, from: Data("\"fast\"".utf8))) == nil)
  }
}
