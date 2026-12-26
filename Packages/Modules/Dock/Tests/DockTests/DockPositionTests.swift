// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// DockFix's axis position: the bar anywhere along its edge, centred by default.
@Suite("Position along the edge")
@MainActor
struct DockPositionTests {
  private let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)
  private let tiles = (0..<8).map { DockTile(id: "app:\($0)", kind: .app(bundleID: "\($0)"), name: "") }

  private func geometry(_ edge: DockEdge, _ position: Double) -> DockGeometry {
    var settings = DockSettings()
    settings.edge = edge
    settings.position = position
    return DockGeometry(settings: settings, tiles: tiles, screen: screen)
  }

  @Test("in the middle by default, as before")
  func middle() {
    #expect(DockSettings().position == 0.5)
    #expect(geometry(.bottom, 0.5).restFrame == CGRect(x: 616, y: 8, width: 478, height: 72))
  }

  @Test("at the start or the end the bar keeps 8 pt from the screen's end; the grown window keeps its centre")
  func ends() {
    let start = geometry(.bottom, 0)
    #expect(start.restFrame.minX == 8)
    #expect(abs(start.expandedFrame.midX - start.restFrame.midX) <= 1)
    let end = geometry(.bottom, 1)
    #expect(end.restFrame.maxX == 1702)
    let top = geometry(.left, 0)
    #expect(top.restFrame.maxY == 1104)
    let bottom = geometry(.right, 1)
    #expect(bottom.restFrame.minY == 8)
    #expect(abs(bottom.expandedFrame.midY - bottom.restFrame.midY) <= 1)
  }

  @Test("out of range reads as the nearest end; DockFix's position comes along")
  func saved() throws {
    let wild = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"position":3}"#.utf8))
    #expect(wild.position == 1)
    let file = #"{"items": [], "theme": {"axisPosition": 0.25}}"#
    #expect(try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings.position == 0.25)
  }
}
