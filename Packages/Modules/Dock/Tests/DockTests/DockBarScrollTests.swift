// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Testing

@testable import Dock

/// The bar's view with "Scroll Through It": a wheel moves the tiles within their range
/// and what lies past the visible bar is cut.
@Suite("Scrolling the bar")
@MainActor
struct DockBarScrollTests {
  private let screen = CGRect(x: 0, y: 0, width: 600, height: 400)

  private func view() -> (DockBarView, DockGeometry) {
    let tiles =
      (0..<10).map { DockTile(id: "app:\($0)", kind: .app(bundleID: "\($0)"), name: "") }
      + [DockTile(id: "divider", kind: .divider, name: ""), DockTile(id: "trash", kind: .trash, name: "Trash")]
    var settings = DockSettings()
    settings.overflow = .scroll
    let geometry = DockGeometry(settings: settings, tiles: tiles, screen: screen)
    let view = DockBarView(frame: CGRect(origin: .zero, size: geometry.expandedFrame.size))
    view.content = DockBarView.Content(
      settings: settings, tiles: tiles, metrics: geometry.metrics, launching: [], trashIsFull: false,
      scrollRange: geometry.scrollRange)
    return (view, geometry)
  }

  private func wheel(_ lines: Int32) throws -> NSEvent {
    let event = try #require(
      CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0))
    return try #require(NSEvent(cgEvent: event))
  }

  @Test("a wheel scrolls the tiles, stopping at both ends")
  func wheelScrolls() throws {
    let (view, geometry) = view()
    #expect(geometry.scrollRange > 0)
    let start = view.restStart
    view.scrollWheel(with: try wheel(-3))
    #expect(view.scrollOffset > 0)
    #expect(view.restStart == start - view.scrollOffset)
    for _ in 0..<50 { view.scrollWheel(with: try wheel(-3)) }
    #expect(view.scrollOffset == geometry.scrollRange)
    for _ in 0..<50 { view.scrollWheel(with: try wheel(3)) }
    #expect(view.scrollOffset == 0)
  }

  @Test("only the visible bar shows, the whole height kept for the magnification")
  func clips() throws {
    let (view, geometry) = view()
    let mask = try #require(view.tilesHost.layer?.mask)
    #expect(mask.frame.width == geometry.restFrame.width)
    #expect(mask.frame.height == view.bounds.height)
    #expect(mask.frame.midX == view.bounds.midX)
    view.content.scrollRange = 0
    #expect(view.tilesHost.layer?.mask == nil)
  }
}
