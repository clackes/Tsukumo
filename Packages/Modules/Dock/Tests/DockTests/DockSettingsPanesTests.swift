// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// System Settings' panes in its tile's menu.
@Suite("System Settings panes")
struct DockSettingsPanesTests {
  private var panes: [DockSettingsPanes.Pane] { DockSettingsPanes.groups.flatMap(\.self) }

  @Test("every pane opens through System Settings' own address")
  func addresses() throws {
    for pane in panes {
      let url = try #require(pane.url)
      #expect(url.scheme == "x-apple.systempreferences")
      #expect(url.absoluteString.hasSuffix(pane.id))
    }
  }

  @Test("each pane once, under its own name, in groups")
  func listing() {
    #expect(Set(panes.map(\.id)).count == panes.count)
    #expect(Set(panes.map(\.title)).count == panes.count)
    #expect(DockSettingsPanes.groups.allSatisfy { !$0.isEmpty })
    #expect(panes.contains { $0.title == "Wi-Fi" } && panes.contains { $0.title == "Desktop & Dock" })
  }
}
