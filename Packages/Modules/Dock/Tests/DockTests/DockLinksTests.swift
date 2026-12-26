// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Testing

@testable import Dock

/// Website shortcuts in the dock (DockFix's website items), drawn as a monogram so
/// nothing is fetched.
@Suite("Dock websites")
@MainActor
struct DockLinksTests {
  private let items: [DockItem] = [.app(DockItems.finder), .divider, .runningApps, .divider, .trash]

  @Test("only http and https pages count; a bare host gets https")
  func addresses() {
    #expect(DockLink.webURL("https://www.apple.com/mac/")?.absoluteString == "https://www.apple.com/mac/")
    #expect(DockLink.webURL(" example.com ")?.absoluteString == "https://example.com")
    #expect(DockLink.webURL("http://localhost:8080")?.host == "localhost")
    #expect(DockLink.webURL("file:///Applications") == nil)
    #expect(DockLink.webURL("mailto:someone@example.com") == nil)
    #expect(DockLink.webURL("ftp://example.com") == nil)
    #expect(DockLink.webURL("   ") == nil)
  }

  @Test("the name and the letter come from the host, without www")
  func names() throws {
    #expect(DockLink.host(of: "https://www.GitHub.com/x") == "github.com")
    #expect(DockLink.monogram(for: "https://www.github.com") == "G")
    #expect(DockLink.monogram(for: "https://9gag.com") == "9")
    #expect(DockLink.monogram(for: "https://-.example") == "E")
    let page = try #require(URL(string: "https://www.apple.com/mac/"))
    #expect(DockLink.item(for: page) == .link(url: "https://www.apple.com/mac/", title: "apple.com"))
  }

  @Test("a site keeps its colour from one launch to the next")
  func hue() {
    #expect(DockLink.hue(for: "https://github.com") == DockLink.hue(for: "https://www.github.com/anything"))
    #expect(DockLink.hue(for: "https://github.com") != DockLink.hue(for: "https://apple.com"))
    #expect((0..<1).contains(DockLink.hue(for: "https://apple.com")))
    // A yellow plate is darkened for the white letter; a blue one is not.
    #expect(DockLink.dimming(hue: 1.0 / 6) < 0.85)
    #expect(DockLink.dimming(hue: 0.66) == 1)
  }

  @Test("the tile is drawn at the size asked for")
  func image() throws {
    let image = try #require(DockLink.image(address: "https://apple.com", pixels: 64))
    #expect(image.width == 64 && image.height == 64)
  }

  @Test("a website joins once, before the Trash's group, and shows as an app-sized tile")
  func adding() {
    let link = DockItem.link(url: "https://apple.com", title: "Apple")
    let added = DockItems.addingLink(link, to: items)
    #expect(added == [.app(DockItems.finder), .divider, .runningApps, link, .divider, .trash])
    #expect(DockItems.addingLink(.link(url: "https://apple.com", title: "Other"), to: added) == added)
    let tiles = DockItems.tiles(items: added, running: [], installedName: { _ in "Finder" })
    let tile = tiles.first { $0.linkURL == "https://apple.com" }
    #expect(tile?.name == "Apple")
    #expect(tile?.id == "link:https://apple.com")
    #expect(tile?.shape == .app)
  }

  @Test("a website can be dragged along the bar and off it")
  func dragging() throws {
    let link = DockItem.link(url: "https://apple.com", title: "Apple")
    let all = [DockItem.app(DockItems.finder), .app("test.mail"), link, .divider, .trash]
    let tiles = DockItems.tiles(items: all, running: [], installedName: { $0 })
    let index = try #require(tiles.firstIndex { $0.linkURL != nil })
    #expect(DockItems.canDrag(tiles[index]))
    #expect(DockItems.canRemove(tiles[index]))
    #expect(DockItems.moving(tileAt: index, to: 1, tiles: tiles, items: all).firstIndex(of: link) == 1)
    #expect(!DockItems.removing(tiles[index], from: all).contains(link))
  }

  @Test("web addresses from a browser open a gap; file addresses are still files")
  func drops() throws {
    let page = try #require(URL(string: "https://www.apple.com/mac/"))
    #expect(DockDrop.isWebPage(page))
    #expect(!DockDrop.isWebPage(URL(fileURLWithPath: "/Applications")))
    #expect(!DockDrop.isApp(page))
    #expect(DockDrop.insertsItems([page]))
    #expect(DockDrop.items(for: [page]) == [.link(url: page.absoluteString, title: "apple.com")])
  }

  @Test("DockFix's websites come along with their label, the address checked")
  func dockFixImport() throws {
    let file = Data(
      #"""
      {"schemaVersion": 1,
       "items": [
        {"id": "1", "kind": "website",
         "config": {"url": "https://github.com", "label": "Code", "iconMode": "favicon",
                    "browser": "com.google.Chrome"}},
        {"id": "2", "kind": "website", "config": {"url": "apple.com"}},
        {"id": "3", "kind": "website", "config": {"url": "javascript:alert(1)"}},
        {"id": "4", "kind": "trash", "config": {}}
       ]}
      """#.utf8)
    let result = try #require(DockFixImport.read(file, over: DockSettings()))
    #expect(result.items.contains(.link(url: "https://github.com", title: "Code")))
    #expect(result.items.contains(.link(url: "https://apple.com", title: "apple.com")))
    #expect(result.skipped == 1)
    #expect(result.settings.linkBrowsers == ["https://github.com": "com.google.Chrome"])
  }

  @Test("a browser comes from DockFix only when it names an app")
  func browsers() throws {
    #expect(DockLink.browser(fromDockFix: "com.apple.Safari") == "com.apple.Safari")
    #expect(DockLink.browser(fromDockFix: "") == nil)
    #expect(DockLink.browser(fromDockFix: "default") == nil)
    #expect(DockLink.browser(fromDockFix: "/Applications/Safari.app") == nil)
    #expect(DockLink.browser(fromDockFix: 3) == nil)
    var settings = DockSettings()
    settings.linkBrowsers["https://apple.com"] = "com.apple.Safari"
    let decoded = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings))
    #expect(decoded.linkBrowsers == ["https://apple.com": "com.apple.Safari"])
    // Every app listed opens web pages, each once.
    let listed = DockLink.browsers().map(\.bundleID)
    #expect(Set(listed).count == listed.count)
  }

  @Test("an old saved dock still reads, and a website survives a save")
  func coding() throws {
    let link = DockItem.link(url: "https://apple.com", title: "Apple")
    let data = try JSONEncoder().encode([DockItem.app(DockItems.finder), link, .trash])
    #expect(try JSONDecoder().decode([DockItem].self, from: data) == [.app(DockItems.finder), link, .trash])
  }
}
