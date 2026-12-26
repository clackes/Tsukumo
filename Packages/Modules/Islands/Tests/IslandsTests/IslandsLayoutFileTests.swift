// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import Testing

@testable import Islands

/// The islands' layouts to and from a file.
@Suite("Islands layout file")
struct IslandsLayoutFileTests {
  private let file = IslandsLayoutFile(
    right: IslandsLayout.defaultGrid(for: .right), left: IslandsLayout.defaultGrid(for: .left),
    strip: TopStripLayout.defaultGrid())

  @Test("a file written is read back the same")
  func roundTrip() throws {
    let data = try file.encoded()
    #expect(IslandsLayoutFile.read(data) == file)
    #expect(String(bytes: data, encoding: .utf8)?.contains("\"version\" : 1") == true)
  }

  @Test("a layout that does not fit its board is left out")
  func misfit() throws {
    var odd = file
    odd.right = WidgetGrid(columns: 3, rows: 2)
    odd.strip = WidgetGrid(columns: TopStripLayout.columns, rows: 1, pages: [[], []])
    let read = try #require(IslandsLayoutFile.read(odd.encoded()))
    #expect(read.right == nil && read.strip == nil)
    #expect(read.left == file.left)
  }

  @Test("other files, other versions and empty ones are refused")
  func refused() throws {
    #expect(IslandsLayoutFile.read(Data("not json".utf8)) == nil)
    #expect(IslandsLayoutFile.read(Data(#"{"name": "a theme"}"#.utf8)) == nil)
    var newer = file
    newer.version = 2
    #expect(IslandsLayoutFile.read(try newer.encoded()) == nil)
    #expect(IslandsLayoutFile.read(try IslandsLayoutFile().encoded()) == nil)
  }
}
