// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// "Use DockFix's Dock": DockFix's `dock.json` read into Tsukumo's items and settings.
@Suite("DockFix import")
@MainActor
struct DockFixImportTests {
  /// The shape of DockFix 5.6's file, with the kinds seen on the maintainer's Mac.
  private let file = Data(
    #"""
    {"schemaVersion": 1,
     "items": [
      {"id": "1", "kind": "app", "config": {"bundleID": "com.apple.apps.launcher"}},
      {"id": "2", "kind": "app", "config": {"bundleID": "com.apple.Music"}},
      {"id": "3", "kind": "app", "config": {"bundleID": "com.apple.Music"}},
      {"id": "4", "kind": "divider", "config": {}},
      {"id": "5", "kind": "runningApps", "config": {}},
      {"id": "6", "kind": "spacer", "config": {"width": "0.4"}},
      {"id": "7", "kind": "clock", "config": {"face": "digital"}},
      {"id": "8", "kind": "nowPlaying", "config": {"sizeClass": "medium"}},
      {"id": "9", "kind": "weather", "config": {}},
      {"id": "10", "kind": "divider", "config": {}},
      {"id": "11", "kind": "trash", "config": {}}
     ],
     "theme": {"edge": "left", "iconSize": 60, "magnification": 1.5, "magnificationEnabled": true,
               "magnificationInfluence": 3, "screenMargin": 12, "showLabels": false, "labelSize": "small"},
     "behavior": {"autoHide": true, "revealDelay": 0.2, "hideDelay": 0, "fullScreenPresence": "never",
                  "hotEdgeThickness": 6, "frontmostClick": "activate", "optionClick": "minimize",
                  "commandClick": "revealInFinder",
                  "shiftClick": "showAllWindows", "launchBounce": false, "hiddenAppBundleIDs": ["com.apple.Safari"]}}
    """#.utf8)

  @Test("items: Finder first and the Trash last; spacers keep their width; unknown kinds are counted")
  func items() throws {
    let result = try #require(DockFixImport.read(file, over: DockSettings()))
    #expect(result.skipped == 1)
    #expect(result.items.count == 10)
    #expect(
      Array(result.items.prefix(3)) == [
        .app("com.apple.finder"), .app("com.apple.apps.launcher"), .app("com.apple.Music"),
      ])
    #expect(result.items[3] == .divider)
    #expect(result.items[4] == .runningApps)
    guard case .spacer(_, let width) = result.items[5] else {
      Issue.record("no spacer")
      return
    }
    #expect(width == 0.4)
    #expect(result.items[6] == .widget(id: "islands.clock", columns: 2))
    #expect(result.items[7] == .widget(id: "island.media", columns: 2))
    #expect(Array(result.items.suffix(2)) == [.divider, .trash])
  }

  @Test("settings with a match come along; the others keep what they were")
  func settings() throws {
    var mine = DockSettings()
    mine.shiftClick = .hide
    mine.showsPreviews = true
    let new = try #require(DockFixImport.read(file, over: mine)).settings
    #expect(new.edge == .left)
    #expect(new.iconSize == 60)
    #expect(new.amount == 1.5)
    #expect(new.reach == 3)
    #expect(new.distance == 12)
    #expect(!new.showsTitles)
    #expect(new.titleSize == .small)
    #expect(!new.bounces)
    #expect(new.autoHides)
    #expect(new.revealDelay == 0.2)
    #expect(new.revealSensitivity == 6)
    #expect(new.fullScreen == .never)
    #expect(new.hiddenApps == ["com.apple.Safari"])
    #expect(new.frontAppClick == .bringForward)
    #expect(new.optionClick == .minimize)
    #expect(new.commandClick == .showInFinder)
    #expect(new.shiftClick == .showAllWindows)
    #expect(new.showsPreviews)
  }

  @Test("the bar's look and the widgets' background come along, as the closest Tsukumo has")
  func look() throws {
    let theme = #"""
      {"items": [], "theme": {"dockMaterial": "color", "dockTint": "#1e6fd9", "dockOpacity": 0.1,
       "backgroundCornerRadius": 30, "dockBorder": true, "iconShape": "circle", "widgetBackgroundOpacity": 0.4,
       "indicator": {"style": "bar", "opacity": 0.55, "scale": 1}}}
      """#
    let new = try #require(DockFixImport.read(Data(theme.utf8), over: DockSettings())).settings
    var expected = DockLook(
      style: .solid, tint: "#1E6FD9", opacity: 0.3, corners: 30, border: true, iconShape: .circle, indicator: .bar)
    expected.markOpacity = 0.55
    #expect(new.look == expected)
    #expect(new.widgetOpacity == 0.4)

    var tinted = DockSettings()
    tinted.look = DockLook(style: .clear, tint: "#FF453A")
    let plain = #"""
      {"items": [], "theme": {"dockMaterial": "liquidGlass", "dockTint": "", "iconShape": "squircle",
       "showWidgetBackgrounds": false, "widgetBackgroundOpacity": 0.2}}
      """#
    let other = try #require(DockFixImport.read(Data(plain.utf8), over: tinted)).settings
    #expect(other.look.style == .glass)
    #expect(other.look.tint == nil)
    #expect(other.look.iconShape == .system)
    #expect(other.widgetOpacity == 0)
    #expect(DockFixImport.read(Data(#"{"items": []}"#.utf8), over: tinted)?.settings.look == tinted.look)

    let faded = #"{"items": [], "theme": {"dockMaterial": "fadedGlass", "indicator": {"style": "corner"}}}"#
    let fadedLook = try #require(DockFixImport.read(Data(faded.utf8), over: DockSettings())).settings.look
    #expect(fadedLook.style == .clear)
    #expect(fadedLook.indicator == .dot)
    let classic = #"{"items": [], "theme": {"dockMaterial": "classic3D"}}"#
    #expect(DockFixImport.read(Data(classic.utf8), over: tinted)?.settings.look.style == .shelf)
  }

  @Test("a file that is not DockFix's reads as nothing")
  func notDockFix() {
    #expect(DockFixImport.read(Data("[]".utf8), over: DockSettings()) == nil)
    #expect(DockFixImport.read(Data("{}".utf8), over: DockSettings()) == nil)
  }
}
