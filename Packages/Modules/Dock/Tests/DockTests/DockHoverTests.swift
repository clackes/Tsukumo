// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Testing

@testable import Dock

/// Along a side edge the window grows to fit the names: that room is not the dock.
@Suite("The pointer on the bar")
@MainActor
struct DockHoverTests {
  private func view(edge: DockEdge) -> DockBarView {
    let tiles = (0..<5).map { DockTile(id: "app:\($0)", kind: .app(bundleID: "\($0)"), name: "App \($0)") }
    var settings = DockSettings()
    settings.edge = edge
    let geometry = DockGeometry(
      settings: settings, tiles: tiles, screen: CGRect(x: 0, y: 0, width: 1_600, height: 1_000))
    let view = DockBarView(frame: CGRect(origin: .zero, size: geometry.expandedFrame.size))
    view.content = DockBarView.Content(
      settings: settings, tiles: tiles, metrics: geometry.metrics, launching: [], trashIsFull: false)
    return view
  }

  @Test(
    "beside a side bar the pointer has left the dock, and coming back it is on it", arguments: [DockEdge.left, .right])
  func side(edge: DockEdge) {
    let view = view(edge: edge)
    var heard: [Bool] = []
    view.onHover = { heard.append($0) }
    let onBar = edge == .left ? 30 : view.bounds.width - 30
    let beside = edge == .left ? view.bounds.width - 60 : 60
    let middle = view.bounds.midY
    view.pointerMoved(to: CGPoint(x: onBar, y: middle))
    #expect(view.isHovering && view.hoveredTileID != nil)
    view.pointerMoved(to: CGPoint(x: beside, y: middle))
    #expect(!view.isHovering && view.hoveredTileID == nil)
    view.pointerMoved(to: CGPoint(x: beside, y: middle + 5))
    view.pointerMoved(to: CGPoint(x: onBar, y: middle))
    #expect(view.isHovering)
    #expect(heard == [true, false, true])
  }

  @Test("a magnified icon is on the bar over its whole width; at the bottom nothing changes")
  func magnified() {
    let side = view(edge: .left)
    let metrics = side.content.metrics
    #expect(side.isOnBar(CGPoint(x: metrics.padding + metrics.icon * max(metrics.amount, 1), y: 100)))
    let bottom = view(edge: .bottom)
    #expect(bottom.isOnBar(CGPoint(x: 100, y: bottom.bounds.height)))
  }
}
