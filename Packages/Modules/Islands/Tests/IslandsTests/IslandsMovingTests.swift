// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import Foundation
import ModuleKit
import Testing

@testable import Islands

@Suite("Moving the islands")
@MainActor
struct IslandsMovingTests {
  private let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)
  private let visible = CGRect(x: 0, y: 0, width: 1710, height: 1074)

  @Test("a position gives a place on the edge and back; near the middle it is the middle")
  func position() {
    for wanted in [0, 0.25, 0.5, 1] {
      let originY = EdgeIslandPlacement.originY(position: wanted, height: 534, visible: visible)
      #expect(visible.minY <= originY && originY + 534 <= visible.maxY)
      #expect(abs(EdgeIslandPlacement.position(originY: originY, height: 534, visible: visible) - wanted) < 0.001)
    }
    #expect(EdgeIslandPlacement.originY(position: 0.5, height: 534, visible: visible) == 270)
    #expect(EdgeIslandPlacement.position(originY: 260, height: 534, visible: visible) == 0.5)
    // Taller than the screen: centred, as before.
    #expect(EdgeIslandPlacement.position(originY: 0, height: 1200, visible: visible) == 0.5)
    #expect(EdgeIslandPlacement.side(midX: 300, screen: screen) == .left)
  }

  @Test("the edge that opens an island is level with it and stays on the screen")
  func trigger() {
    let top = CGRect(x: 1526, y: 540, width: 184, height: 534)
    let strip = EdgeIslandPlacement.trigger(side: .right, island: top, visible: visible, screen: screen, share: 0.4)
    #expect(strip.minX == 1709 && strip.minY >= top.minY && strip.maxY <= visible.maxY)
  }

  @Test("the strip goes on either side of the notch, never under it")
  func strip() {
    let notch: ClosedRange<CGFloat> = 751...959
    let size = CGSize(width: 544, height: 96)
    for spot in [
      StripSpot(), StripSpot(side: .left, distance: 1), StripSpot(side: .right), StripSpot(side: .right, distance: 0.5),
    ] {
      let frame = TopStripGeometry.frame(size: size, screen: screen, menuBarHeight: 38, notch: notch, spot: spot)
      #expect(screen.contains(frame) && (frame.maxX <= 751 || frame.minX >= 959))
      let back = TopStripGeometry.spot(for: frame, screen: screen, notch: notch)
      #expect(back.side == spot.side && abs(back.distance - spot.distance) < 0.01)
    }
  }

  @Test("swapped sides take their height and switch along; older saves start in the middle")
  func preferences() throws {
    let old = try JSONDecoder().decode(EdgePreferences.self, from: Data(#"{"right":true,"left":false}"#.utf8))
    #expect(old.rightPosition == 0.5 && old.leftPosition == 0.5 && old.stripSpot == StripSpot())
    var moved = old
    moved.setPosition(0.2, .right)
    moved.swapSides()
    #expect(moved.left && !moved.right && moved.position(.left) == 0.2 && moved.position(.right) == 0.5)
    #expect(try JSONDecoder().decode(EdgePreferences.self, from: JSONEncoder().encode(moved)) == moved)
  }

  @Test("the launcher's pinned apps join the shared list; files and folders stay with it")
  func launcher() throws {
    let defaults = try #require(UserDefaults(suiteName: "launcher-\(UUID().uuidString)"))
    let favorites = ModuleSettingsStore(defaults: defaults).shared(FavoriteApps.self)
    var saved = LauncherSaved()
    saved.pinned = ["/System/Applications/Calculator.app", "/Users"]
    let model = LauncherModel(saved: saved, favorites: favorites)
    #expect(favorites.apps == ["com.apple.calculator"] && model.saved.pinned == ["/Users"])
    #expect(model.isPinned("/System/Applications/Calculator.app") && model.isPinned("/Users"))
    model.togglePin("/System/Applications/Calculator.app")
    #expect(favorites.apps.isEmpty && !model.isPinned("/System/Applications/Calculator.app"))
  }

  @Test("a hold frees the island; a click, a quick drag or a hold on text does not")
  func hold() async throws {
    let panel = IslandPanel.make()
    panel.setFrame(CGRect(x: 0, y: 0, width: 184, height: 534), display: false)
    let view = NSView(frame: CGRect(x: 0, y: 0, width: 184, height: 534))
    let text = NSTextView(frame: CGRect(x: 0, y: 0, width: 184, height: 50))
    view.addSubview(text)
    panel.contentView = view
    var pointer = CGPoint(x: 90, y: 300)
    var pressed = true
    let drag = IslandDrag(holdDelay: .milliseconds(20), pointer: { pointer }, isPressed: { pressed })
    var log: [String] = []
    drag.onBegin = { _ in log.append("begin") }
    drag.onMove = { _ in log.append("move") }
    drag.onEnd = { log.append("end") }
    let event = { (type: NSEvent.EventType, at: CGPoint) throws -> NSEvent in
      try #require(
        NSEvent.mouseEvent(
          with: type, location: at, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
          eventNumber: 0, clickCount: 1, pressure: 1))
    }
    let middle = CGPoint(x: 90, y: 300)
    #expect(try !drag.handle(event(.leftMouseDown, middle), in: panel))
    // As long as a slow machine takes.
    for _ in 0..<500 where !drag.isDragging { try await Task.sleep(for: .milliseconds(10)) }
    #expect(drag.isDragging)
    pointer.x += 40
    #expect(try drag.handle(event(.leftMouseDragged, middle), in: panel))
    #expect(try drag.handle(event(.leftMouseUp, middle), in: panel))
    #expect(log == ["begin", "move", "end"] && !drag.isDragging)

    // Moved before the hold: a widget's own drag.
    _ = try drag.handle(event(.leftMouseDown, middle), in: panel)
    pointer.x += 20
    #expect(try !drag.handle(event(.leftMouseDragged, middle), in: panel))
    try await Task.sleep(for: .milliseconds(80))
    // On text, and a button already released.
    _ = try drag.handle(event(.leftMouseDown, CGPoint(x: 90, y: 20)), in: panel)
    try await Task.sleep(for: .milliseconds(80))
    pressed = false
    _ = try drag.handle(event(.leftMouseDown, middle), in: panel)
    try await Task.sleep(for: .milliseconds(80))
    #expect(log.count == 3 && !drag.isDragging)
  }

  @Test("dropped on the other edge, an island takes its widgets, height and switch there")
  func swapping() throws {
    let defaults = try #require(UserDefaults(suiteName: "moving-\(UUID().uuidString)"))
    let settings = ModuleSettingsStore(defaults: defaults)
    let events = EventBus()
    let taps = InputTapService()
    let module = IslandsModule(
      context: ModuleContext(
        moduleID: "islands", resources: ResourceBag(), events: events, surfaces: SurfaceManager(defaults: defaults),
        inputTaps: taps, settings: settings, hotkeys: Hotkeys(), sampler: SharedSampler()))
    let ids = { (side: EdgeSide) -> [String] in
      let grid: WidgetGrid? = settings.value(forKey: IslandsLayout.key(side), moduleID: "islands")
      return IslandsLayout.validated(grid, side: side).pages.flatMap { $0.map(\.widgetID) }
    }
    let (left, right) = (ids(.left), ids(.right))
    module.move(.right, to: .right, position: 0.1)
    #expect(module.preferences.rightPosition == 0.1 && ids(.right) == right)
    module.move(.right, to: .left, position: 0.8)
    #expect(ids(.left) == right && ids(.right) == left)
    #expect(module.preferences.left && !module.preferences.right && module.preferences.leftPosition == 0.8)
    module.swapIslands()
    #expect(ids(.left) == left && ids(.right) == right && module.preferences.right)
  }
}
