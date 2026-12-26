// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// DockFix's full-width bar: the glass edge to edge, the tiles at its start, middle or end.
@Suite("Full-width bar")
@MainActor
struct DockFullWidthTests {
  private let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)
  private let tiles = (0..<8).map { DockTile(id: "app:\($0)", kind: .app(bundleID: "\($0)"), name: "") }

  @Test("the tiles start in the middle, or at an end of the bar")
  func restStart() {
    #expect(DockAlignment.restStart(mainLength: 1000, restLength: 400, barLength: nil, alignment: .leading) == 300)
    #expect(DockAlignment.restStart(mainLength: 1000, restLength: 400, barLength: 900, alignment: .center) == 300)
    #expect(DockAlignment.restStart(mainLength: 1000, restLength: 400, barLength: 900, alignment: .leading) == 50)
    #expect(DockAlignment.restStart(mainLength: 1000, restLength: 400, barLength: 900, alignment: .trailing) == 550)
    // A bar shorter than the tiles leaves them in the middle.
    #expect(DockAlignment.restStart(mainLength: 1000, restLength: 400, barLength: 300, alignment: .leading) == 300)
  }

  @Test("the window runs edge to edge, in the middle whatever the position")
  func geometry() {
    var settings = DockSettings()
    settings.position = 0
    let fitted = DockGeometry(settings: settings, tiles: tiles, screen: screen)
    #expect(fitted.barLength == nil)
    #expect(fitted.restFrame.width == 478)
    settings.look.fullWidth = true
    let full = DockGeometry(settings: settings, tiles: tiles, screen: screen)
    #expect(full.barLength == 1694)
    #expect(full.restFrame == CGRect(x: 8, y: 8, width: 1694, height: 72))
    #expect(full.metrics.icon == settings.iconSize)
    settings.edge = .left
    let side = DockGeometry(settings: settings, tiles: tiles, screen: screen)
    #expect(side.restFrame.height == 1096)
  }

  @Test("saved with the look, and missing in older saves")
  func coding() throws {
    var look = DockLook()
    look.fullWidth = true
    look.alignment = .trailing
    let data = try JSONEncoder().encode(look)
    #expect(try JSONDecoder().decode(DockLook.self, from: data) == look)
    let old = try JSONDecoder().decode(DockLook.self, from: Data("{}".utf8))
    #expect(!old.fullWidth && old.alignment == .center)
  }

  @Test("DockFix's full width and alignment come along")
  func imported() throws {
    #expect(DockAlignment(dockFix: "left") == .leading && DockAlignment(dockFix: "end") == .trailing)
    #expect(DockAlignment(dockFix: "odd") == nil)
    let file = #"{"items": [], "theme": {"fullWidth": true, "fullWidthAlignment": "leading"}}"#
    let look = try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings.look
    #expect(look.fullWidth && look.alignment == .leading)
  }
}
