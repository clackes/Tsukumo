// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Testing

@testable import Islands

@Suite("Edge island beside the dock")
struct EdgeIslandPlacementTests {
  private let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)
  private let left = CGRect(x: 0, y: 270, width: 184, height: 534)
  private let right = CGRect(x: 1526, y: 270, width: 184, height: 534)
  /// The dock's frames measured on 25 Dec 2026, when it covered both islands.
  private let leftDock = CGRect(x: 8, y: 0, width: 72, height: 1074)
  private let rightDock = CGRect(x: 1630, y: 0, width: 72, height: 1074)

  private func placed(_ side: EdgeSide, _ dock: CGRect?) -> CGRect {
    let island = side == .left ? left : right
    let inset = EdgeIslandPlacement.inset(side: side, screen: screen, island: island, dock: dock)
    return EdgeIslandPlacement.offset(island, side: side, by: inset)
  }

  @Test("a dock on the same edge no longer covers the island")
  func sameEdge() {
    #expect(!placed(.left, leftDock).intersects(leftDock))
    #expect(placed(.left, leftDock).minX == leftDock.maxX + EdgeIslandPlacement.gapBesideDock)
    #expect(!placed(.right, rightDock).intersects(rightDock))
    #expect(placed(.right, rightDock).maxX == rightDock.minX - EdgeIslandPlacement.gapBesideDock)
  }

  @Test("no dock, one on the other edge, on another screen or above the island: flush with the edge")
  func otherwiseFlush() {
    #expect(placed(.left, nil) == left)
    #expect(placed(.left, rightDock) == left)
    #expect(placed(.right, leftDock) == right)
    #expect(placed(.left, leftDock.offsetBy(dx: -1710, dy: 0)) == left)
    #expect(placed(.left, CGRect(x: 8, y: 850, width: 72, height: 200)) == left)
  }

  @Test("the way from the edge to the island counts as on the island")
  func reach() {
    let island = placed(.left, leftDock)
    let reach = EdgeIslandPlacement.reach(island, side: .left, screen: screen)
    #expect(reach.contains(CGPoint(x: 1, y: 500)) && reach.contains(CGPoint(x: 40, y: 500)))
    #expect(reach.maxX == island.maxX)
    let mirrored = EdgeIslandPlacement.reach(placed(.right, rightDock), side: .right, screen: screen)
    #expect(mirrored.contains(CGPoint(x: 1709, y: 500)))
  }
}
