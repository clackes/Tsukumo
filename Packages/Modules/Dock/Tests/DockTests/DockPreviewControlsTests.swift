// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// DockFix's "window preview controls": which buttons a window's preview shows.
@Suite("Buttons on window previews")
struct DockPreviewControlsTests {
  @Test("names become buttons in the title bar's order, unknown ones left out")
  func listed() {
    #expect(DockWindowAction.listed(["fullScreen", "close"]) == [.close, .fullScreen])
    #expect(DockWindowAction.listed(["zoom", "minimize", "minimize"]) == [.minimize])
    #expect(DockWindowAction.listed([]).isEmpty)
  }

  @Test("a minimised window keeps only Close")
  func minimised() {
    let all = DockWindowAction.allCases
    #expect(DockWindowAction.shown(all, minimized: false) == all)
    #expect(DockWindowAction.shown(all, minimized: true) == [.close])
    #expect(DockWindowAction.shown([.minimize, .fullScreen], minimized: true).isEmpty)
  }

  @Test("all three by default; a saved choice, even none, is kept")
  func decoding() throws {
    #expect(DockSettings().previewControls == [.close, .minimize, .fullScreen])
    #expect(try JSONDecoder().decode(DockSettings.self, from: Data("{}".utf8)).previewControls.count == 3)
    var settings = DockSettings()
    settings.previewControls = [.minimize]
    let data = try JSONEncoder().encode(settings)
    #expect(try JSONDecoder().decode(DockSettings.self, from: data).previewControls == [.minimize])
    settings.previewControls = []
    let none = try JSONEncoder().encode(settings)
    #expect(try JSONDecoder().decode(DockSettings.self, from: none).previewControls.isEmpty)
    let newer = Data(#"{"previewControls": ["close", "pin"]}"#.utf8)
    #expect(try JSONDecoder().decode(DockSettings.self, from: newer).previewControls == [.close])
  }

  @Test("DockFix's choice comes along")
  func imported() throws {
    let json = #"{"items": [], "behavior": {"windowPreviewControls": ["close", "fullScreen"]}}"#
    let result = try #require(DockFixImport.read(Data(json.utf8), over: DockSettings()))
    #expect(result.settings.previewControls == [.close, .fullScreen])
    let without = try #require(DockFixImport.read(Data(#"{"items": []}"#.utf8), over: DockSettings()))
    #expect(without.settings.previewControls == DockWindowAction.allCases)
  }
}
