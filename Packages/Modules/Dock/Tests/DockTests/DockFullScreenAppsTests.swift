// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// DockFix's full-screen app rules: an app's own choice in place of the general one.
@Suite("Full-screen apps")
struct DockFullScreenAppsTests {
  @Test("an app's rule wins over the general choice")
  func presence() {
    var settings = DockSettings()
    settings.fullScreen = .always
    settings.fullScreenRules = ["com.apple.Keynote": .never]
    #expect(settings.fullScreenPresence(for: "com.apple.Keynote") == .never)
    #expect(settings.fullScreenPresence(for: "com.apple.Safari") == .always)
    #expect(settings.fullScreenPresence(for: nil) == .always)
  }

  @Test("the bar joins full-screen desktops when some choice shows it there")
  func joining() {
    var settings = DockSettings()
    settings.fullScreen = .never
    #expect(!settings.joinsFullScreen)
    settings.fullScreenRules = ["a": .never]
    #expect(!settings.joinsFullScreen)
    settings.fullScreenRules = ["a": .always]
    #expect(settings.joinsFullScreen)
    settings.fullScreen = .atEdge
    settings.fullScreenRules = [:]
    #expect(settings.joinsFullScreen)
  }

  @Test("full screen is read only when a choice depends on it")
  func checking() {
    var settings = DockSettings()
    settings.fullScreen = .always
    #expect(!settings.checksFullScreen)
    settings.fullScreenRules = ["a": .always]
    #expect(settings.checksFullScreen)
    settings.fullScreenRules = [:]
    settings.fullScreen = .atEdge
    #expect(settings.checksFullScreen)
  }

  @Test("saved, and DockFix's rules come along")
  func codingAndImport() throws {
    var settings = DockSettings()
    settings.fullScreenRules = ["a": .never, "b": .always]
    let data = try JSONEncoder().encode(settings)
    #expect(try JSONDecoder().decode(DockSettings.self, from: data).fullScreenRules == settings.fullScreenRules)
    let file = #"""
      {"items": [], "behavior": {"fullScreenAppRules": {"a": "hidden", "b": "onReveal", "c": "visible", "d": "odd"}}}
      """#
    let imported = try #require(DockFixImport.read(Data(file.utf8), over: DockSettings())).settings
    #expect(imported.fullScreenRules == ["a": .never, "b": .atEdge, "c": .always])
  }
}
