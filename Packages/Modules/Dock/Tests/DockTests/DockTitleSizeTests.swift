// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import QuartzCore
import Testing

@testable import Dock

/// The names shown on hover, in DockFix's three sizes.
@Suite("Name size")
@MainActor
struct DockTitleSizeTests {
  @Test("medium by default, as before; older saves and unknown sizes read as medium")
  func saved() throws {
    #expect(DockSettings().titleSize == .medium)
    let unknown = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"titleSize":"huge"}"#.utf8))
    #expect(unknown.titleSize == .medium)
  }

  @Test("the badge grows with the size; medium keeps the old 24 pt")
  func badge() {
    let badge = TitleBadge(parent: CALayer())
    let heights = DockTitleSize.allCases.map { size -> CGFloat in
      badge.nameSize = size
      return badge.size(for: "Terminal").height
    }
    #expect(heights == [22, 24, 26])
    badge.nameSize = .small
    let small = badge.size(for: "Terminal").width
    badge.nameSize = .large
    #expect(badge.size(for: "Terminal").width > small)
  }
}
