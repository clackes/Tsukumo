// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import DesignSystem
import ModuleKit
import Testing

@testable import Island

@Suite("Island swipes")
struct IslandSwipeTests {
  @Test("a swipe fires once, on the dominant axis, after the threshold")
  func firesOnce() {
    var recognizer = IslandSwipeRecognizer()
    #expect(recognizer.feed(.began, dx: 0, dy: 6) == nil)
    #expect(recognizer.feed(.changed, dx: 1, dy: 10) == nil)
    #expect(recognizer.feed(.changed, dx: 1, dy: 10) == .down)
    // Same gesture: no second swipe, whatever the fingers do next.
    #expect(recognizer.feed(.changed, dx: 0, dy: -80) == nil)
    #expect(recognizer.feed(.ended, dx: 0, dy: 0) == nil)
    #expect(recognizer.feed(.began, dx: -30, dy: 2) == .left)
  }

  @Test("diagonal travel without a dominant axis does not swipe")
  func diagonal() {
    var recognizer = IslandSwipeRecognizer()
    #expect(recognizer.feed(.began, dx: 20, dy: 20) == nil)
    #expect(recognizer.feed(.changed, dx: 20, dy: 18) == nil)
  }

  @Test("events outside a gesture (inertia, mouse wheel) are ignored")
  func ignoresOther() {
    var recognizer = IslandSwipeRecognizer()
    #expect(recognizer.feed(.other, dx: 0, dy: -200) == nil)
    #expect(recognizer.feed(.began, dx: 0, dy: -30) == .up)
  }

  @Test("down opens, up closes, left and right turn pages only on the open island")
  func actions() {
    #expect(IslandSwipe.down.action(isOpen: false) == .open)
    #expect(IslandSwipe.down.action(isOpen: true) == nil)
    #expect(IslandSwipe.up.action(isOpen: true) == .close)
    #expect(IslandSwipe.left.action(isOpen: true) == .page(1))
    #expect(IslandSwipe.right.action(isOpen: true) == .page(-1))
    #expect(IslandSwipe.left.action(isOpen: false) == nil)
  }

  @Test("on the closed island left and right change track, as NotchNook; invertible; pages stay pages")
  func tracks() {
    #expect(IslandSwipe.left.action(isOpen: false, changesTrack: true) == .track(1))
    #expect(IslandSwipe.right.action(isOpen: false, changesTrack: true) == .track(-1))
    #expect(IslandSwipe.left.action(isOpen: false, changesTrack: true, invertsTrack: true) == .track(-1))
    #expect(IslandSwipe.right.action(isOpen: false, changesTrack: true, invertsTrack: true) == .track(1))
    #expect(IslandSwipe.left.action(isOpen: true, changesTrack: true) == .page(1))
    #expect(IslandSwipe.down.action(isOpen: false, changesTrack: true) == .open)
    #expect(IslandSwipe.right.action(isOpen: false, changesTrack: false) == nil)
  }

  @Test("on by default, the next track to the left")
  @MainActor
  func defaults() {
    let model = IslandModel()
    #expect(model.swipeChangesTrack)
    #expect(!model.invertsTrackSwipe)
  }

  @Test("the player is page 0 and the widget pages follow; turning stops at the ends")
  @MainActor
  func turnPages() {
    let model = IslandModel()
    #expect(!model.turnPage(1))
    var grid = WidgetGrid(columns: 4, rows: 2)
    grid.add("a", size: WidgetSize(columns: 4, rows: 2))
    grid.add("b", size: .small)
    model.board = WidgetBoardModel(grid: grid)
    #expect(!model.turnPage(-1))
    #expect(model.turnPage(1) && model.showsWidgets && model.board?.currentPage == 0)
    #expect(model.turnPage(1) && model.board?.currentPage == 1)
    #expect(!model.turnPage(1))
    #expect(model.turnPage(-1) && model.turnPage(-1) && !model.showsWidgets)
  }

  @Test("peek (pointer over the closed notch in click mode) only on a real notch, below any content")
  func peek() {
    #expect(IslandGeometry.presentation(isOpen: false, activity: nil, hasNotch: true, peeking: true) == .peek)
    #expect(IslandGeometry.presentation(isOpen: false, activity: nil, hasNotch: false, peeking: true) == .collapsed)
    let charging = IslandGeometry.presentation(
      isOpen: false, activity: .charging(percent: 80), hasNotch: true, peeking: true)
    #expect(charging == .compact)
    #expect(IslandGeometry.presentation(isOpen: true, activity: nil, hasNotch: true, peeking: true) == .expanded)
  }
}
