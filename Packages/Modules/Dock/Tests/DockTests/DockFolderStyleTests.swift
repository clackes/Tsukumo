// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// Folders open as a grid, a fan or their Finder window, as DockFix's folder modes.
@Suite("Folder styles")
@MainActor
struct DockFolderStyleTests {
  @Test("a grid unless chosen otherwise; a fan only at the bottom edge; kept per folder")
  func style() throws {
    var settings = DockSettings()
    #expect(settings.folderStyle("/Users/me/Downloads") == .grid)
    settings.folderStyles["/Users/me/Downloads"] = .fan
    settings.folderStyles["/Users/me/Documents"] = .finder
    #expect(settings.folderStyle("/Users/me/Downloads") == .fan)
    #expect(settings.folderStyle("/Users/me/Documents") == .finder)
    settings.edge = .left
    #expect(settings.folderStyle("/Users/me/Downloads") == .grid)
    #expect(settings.folderStyle("/Users/me/Documents") == .finder)
    let saved = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(saved.folderStyles == settings.folderStyles)
    let odd = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"folderStyles": {"/x": "spiral"}}"#.utf8))
    #expect(odd.folderStyles.isEmpty)
  }

  @Test("centred over the blurred screen, on any edge, saved by name")
  func centered() throws {
    var settings = DockSettings()
    settings.folderStyles["/Users/me/Downloads"] = .centered
    #expect(settings.folderStyle("/Users/me/Downloads") == .centered)
    settings.edge = .right
    #expect(settings.folderStyle("/Users/me/Downloads") == .centered)
    let saved = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(saved.folderStyles["/Users/me/Downloads"] == .centered)
    #expect(DockFolderStyle.allCases.map(\.rawValue) == ["grid", "fan", "centered", "finder"])
    #expect(DockFolderStyle.centered.title == "Center of the Screen")
  }

  @Test("the fan rises from the tile and leans right, more and more, about 20° at the top")
  func fan() {
    let places = (0...DockFanView.limit).map(DockFanView.place)
    #expect(places[0].offset.width < 1)
    #expect(abs(places[0].offset.height - DockFanView.row / 2) < 0.1)
    for (lower, upper) in zip(places, places.dropFirst()) {
      #expect(upper.offset.height > lower.offset.height)
      #expect(upper.offset.width > lower.offset.width)
      #expect(upper.degrees > lower.degrees)
    }
    #expect((18...26).contains(places[DockFanView.limit].degrees))
  }
}
