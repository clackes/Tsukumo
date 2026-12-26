// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import Testing

@testable import Island

/// Opening by click while the island is still growing under the pointer.
@MainActor
@Suite("Island click")
struct IslandClickTests {
  @Test("a press opens the closed island at once, but not the open one or a card with buttons")
  func press() throws {
    let model = IslandModel()
    model.activation = .click
    model.animationSpeed = .slowest
    var taps = 0
    let actions = IslandActions(tap: { taps += 1 }, send: { _ in }, removeFromShelf: { _ in }, airDropAll: {})
    let bag = ResourceBag()
    let controller = IslandPanelController(model: model, actions: actions, resources: bag)
    defer { bag.cancelAll() }
    // Without a screen (a headless runner) there is no panel to press.
    guard let panel = controller.panel else { return }
    controller.apply(.peek)
    try press(panel)
    #expect(taps == 1)
    controller.apply(.alertCard)
    try press(panel)
    controller.apply(.expanded)
    try press(panel)
    #expect(taps == 1)
  }

  @Test("the tracking area stays the same while the shape changes")
  func trackingArea() throws {
    let view = IslandContainerView(frame: CGRect(x: 0, y: 0, width: 200, height: 38))
    view.updateTrackingAreas()
    let area = try #require(view.trackingAreas.first)
    view.setFrameSize(CGSize(width: 420, height: 300))
    view.updateTrackingAreas()
    #expect(view.trackingAreas.count == 1)
    #expect(view.trackingAreas.first === area)
  }

  private func press(_ panel: NSPanel) throws {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      // Outside every view: only the panel itself sees it.
      let event = try #require(
        NSEvent.mouseEvent(
          with: type, location: CGPoint(x: -500, y: -500), modifierFlags: [], timestamp: 0,
          windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
      panel.sendEvent(event)
    }
  }
}
