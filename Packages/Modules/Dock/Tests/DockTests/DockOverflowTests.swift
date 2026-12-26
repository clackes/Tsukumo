// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

/// DockFix's overflow: a bar too long for its edge gets smaller icons, or leaves out
/// what does not fit, from the end, keeping the Trash.
@Suite("Too long for the edge")
@MainActor
struct DockOverflowTests {
  private let screen = CGRect(x: 0, y: 0, width: 600, height: 400)
  private let metrics = DockSettings().metrics()

  private func apps(_ count: Int) -> [DockTile] {
    (0..<count).map { DockTile(id: "app:\($0)", kind: .app(bundleID: "\($0)"), name: "") }
  }

  private let divider = DockTile(id: "divider", kind: .divider, name: "")
  private let trash = DockTile(id: "trash", kind: .trash, name: "Trash")

  @Test("making the icons smaller shows every tile")
  func scales() {
    let tiles = apps(10) + [divider, trash]
    #expect(DockOverflow.scaleToFit.shown(tiles, metrics: metrics, available: 300) == tiles)
  }

  @Test("with room enough nothing is left out")
  func fits() {
    let tiles = apps(3) + [divider, trash]
    #expect(DockOverflow.clip.shown(tiles, metrics: metrics, available: 584) == tiles)
  }

  @Test("the last apps go first; the Trash and its divider stay")
  func clipsFromTheEnd() {
    let tiles = apps(10) + [divider, trash]
    let shown = DockOverflow.clip.shown(tiles, metrics: metrics, available: 584)
    #expect(shown.map(\.id) == (0..<8).map { "app:\($0)" } + ["divider", "trash"])
    #expect(Magnification.restLength(shapes: shown.map(\.shape), metrics: metrics) <= 584)
  }

  @Test("a widget's group goes whole, leaving one divider")
  func widgetGroup() {
    let widget = DockTile(id: "widget:clock", kind: .widget(id: "islands.clock", columns: 4), name: "")
    let tiles = apps(6) + [divider, widget, DockTile(id: "divider2", kind: .divider, name: ""), trash]
    let shown = DockOverflow.clip.shown(tiles, metrics: metrics, available: 584)
    #expect(shown.map(\.id) == (0..<6).map { "app:\($0)" } + ["divider", "trash"])
  }

  @Test("with only the Trash left, nothing more goes")
  func keepsTheTrash() {
    let tiles = apps(2) + [divider, trash]
    #expect(DockOverflow.clip.shown(tiles, metrics: metrics, available: 10).map(\.id) == ["trash"])
  }

  @Test("left out, the icons keep their size; made smaller, every tile stays")
  func geometry() {
    let tiles = apps(10) + [divider, trash]
    var settings = DockSettings()
    let smaller = DockGeometry(settings: settings, tiles: tiles, screen: screen)
    #expect(smaller.tiles == tiles)
    #expect(smaller.metrics.icon < settings.iconSize)
    settings.overflow = .clip
    let clipped = DockGeometry(settings: settings, tiles: tiles, screen: screen)
    #expect(clipped.tiles.count == 10)
    #expect(clipped.metrics.icon == settings.iconSize)
    #expect(clipped.restFrame.width <= screen.width - 16)
  }

  @Test("running past the edge, the icons keep their size and the bar follows its position")
  func unbounded() {
    let tiles = apps(10) + [divider, trash]
    var settings = DockSettings()
    settings.overflow = .unbounded
    let middle = DockGeometry(settings: settings, tiles: tiles, screen: screen)
    #expect(middle.tiles == tiles)
    #expect(middle.metrics.icon == settings.iconSize)
    let length = Magnification.restLength(shapes: tiles.map(\.shape), metrics: middle.metrics)
    #expect(middle.restFrame.width == length.rounded(.up) || middle.restFrame.width == length.rounded(.down))
    #expect(abs(middle.restFrame.midX - 300) <= 1)
    #expect(middle.expandedFrame.width > middle.restFrame.width)
    settings.position = 0
    let start = DockGeometry(settings: settings, tiles: tiles, screen: screen)
    #expect(start.restFrame.minX == 8)
    // A bar that fits is placed as before.
    let few = DockGeometry(settings: settings, tiles: apps(3) + [divider, trash], screen: screen)
    #expect(few.restFrame.minX == 8)
    settings.position = 0.5
    settings.look.fullWidth = true
    let full = DockGeometry(settings: settings, tiles: tiles, screen: screen)
    #expect(full.barLength == length)
  }

  @Test("scrolling, the icons keep their size inside a bar as long as the room")
  func scrolls() {
    let tiles = apps(10) + [divider, trash]
    var settings = DockSettings()
    settings.overflow = .scroll
    let geometry = DockGeometry(settings: settings, tiles: tiles, screen: screen)
    #expect(geometry.tiles == tiles)
    #expect(geometry.metrics.icon == settings.iconSize)
    #expect(geometry.restFrame == CGRect(x: 8, y: 8, width: 584, height: 72))
    let length = Magnification.restLength(shapes: tiles.map(\.shape), metrics: geometry.metrics)
    #expect(geometry.scrollRange == length - 584)
    let content = DockBarView.Content(
      settings: settings, tiles: tiles, metrics: geometry.metrics, launching: [], trashIsFull: false,
      scrollRange: geometry.scrollRange)
    #expect(content.scrollRange == geometry.scrollRange)
    // Tiles that fit do not scroll.
    #expect(DockGeometry(settings: settings, tiles: apps(3) + [divider, trash], screen: screen).scrollRange == 0)
  }

  @Test("a scroll moves the tiles within their range, sideways along a bottom bar")
  func scrollEvents() {
    #expect(DockScroll.offset(10, by: 30, range: 100) == 40)
    #expect(DockScroll.offset(10, by: -30, range: 100) == 0)
    #expect(DockScroll.offset(90, by: 30, range: 100) == 100)
    // Two fingers: along the bar only; content moving left shows what is further right.
    #expect(DockScroll.delta(dx: -12, dy: 2, precise: true, edge: .bottom) == 12)
    #expect(DockScroll.delta(dx: 1, dy: 9, precise: true, edge: .bottom) == nil)
    #expect(DockScroll.delta(dx: 1, dy: -9, precise: true, edge: .left) == 9)
    // A wheel either way, a line at a time.
    #expect(DockScroll.delta(dx: 0, dy: -1, precise: false, edge: .bottom) == 10)
    #expect(DockScroll.delta(dx: 0, dy: 0, precise: false, edge: .bottom) == nil)
  }

  @Test("saved, missing and unknown values")
  func decoding() throws {
    var settings = DockSettings()
    settings.overflow = .clip
    let data = try JSONEncoder().encode(settings)
    #expect(try JSONDecoder().decode(DockSettings.self, from: data).overflow == .clip)
    #expect(try JSONDecoder().decode(DockSettings.self, from: Data("{}".utf8)).overflow == .scaleToFit)
    let unbounded = Data(#"{"overflow": "unbounded"}"#.utf8)
    #expect(try JSONDecoder().decode(DockSettings.self, from: unbounded).overflow == .unbounded)
    let unknown = Data(#"{"overflow": "wrap"}"#.utf8)
    #expect(try JSONDecoder().decode(DockSettings.self, from: unknown).overflow == .scaleToFit)
  }

  @Test("DockFix's overflow comes along when there is a match")
  func imported() throws {
    let clip = #"{"items": [], "behavior": {"overflow": "clip"}}"#
    #expect(try #require(DockFixImport.read(Data(clip.utf8), over: DockSettings())).settings.overflow == .clip)
    var before = DockSettings()
    before.overflow = .clip
    let scroll = #"{"items": [], "behavior": {"overflow": "scroll"}}"#
    #expect(try #require(DockFixImport.read(Data(scroll.utf8), over: before)).settings.overflow == .scroll)
    let other = #"{"items": [], "behavior": {"overflow": "wrap"}}"#
    #expect(try #require(DockFixImport.read(Data(other.utf8), over: before)).settings.overflow == .clip)
  }
}
