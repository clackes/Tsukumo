// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock

@Suite("Magnification")
struct MagnificationTests {
  /// DockFix's defaults: 52 pt icons, 6 pt spacing, 10 pt padding, 1.35×, reach 2.0.
  private let metrics = DockSettings().metrics()
  private let eight = [TileShape](repeating: .app, count: 8)

  @Test("the raised cosine matches DockFix's measured falloff")
  func falloff() {
    #expect(metrics.radius == (2.0 + 0.3) * 58)
    #expect(Magnification.scale(distance: 0, metrics: metrics, focus: 1) == 1.35)
    // Measured: 1.17× at 68 pt from the pointer, 1.0× at about 130 pt.
    let at68 = Magnification.scale(distance: 68, metrics: metrics, focus: 1)
    #expect(abs(at68 - 1.17) < 0.02)
    #expect(Magnification.scale(distance: 134, metrics: metrics, focus: 1) == 1)
    #expect(Magnification.scale(distance: -68, metrics: metrics, focus: 1) == at68)
    #expect(abs(Magnification.scale(distance: 0, metrics: metrics, focus: 0.5) - 1.175) < 1e-9)
  }

  @Test("at rest every tile is an icon and the bar is as long as its contents")
  func rest() {
    let layout = Magnification.layout(shapes: eight, metrics: metrics, pointer: nil, focus: 1)
    #expect(layout.start == 0)
    #expect(layout.length == 8 * 52 + 7 * 6 + 20)
    #expect(layout.slots.allSatisfy { $0.length == 52 && $0.size == 52 })
    #expect(layout.slots[1].offset == 10 + 58)
  }

  @Test("a divider makes a 24 pt gap and never magnifies")
  func divider() {
    let shapes: [TileShape] = [.app, .divider, .app]
    let centers = Magnification.restCenters(shapes: shapes, metrics: metrics)
    // Icon centre 10 + 26; divider centre 10 + 52 + 6 + 6; next icon 10 + 52 + 6 + 12 + 6 + 26.
    #expect(centers == [36.0, 74.0, 112.0])
    let layout = Magnification.layout(shapes: shapes, metrics: metrics, pointer: centers[1], focus: 1)
    #expect(layout.slots[1].length == 12)
    #expect(layout.slots[2].offset - (layout.slots[0].offset + layout.slots[0].length) == 24)
  }

  @Test("the bar widens evenly on both sides and tiles never overlap")
  func widening() {
    let centers = Magnification.restCenters(shapes: eight, metrics: metrics)
    for pointer in stride(from: 0.0, through: 500, by: 7) {
      let layout = Magnification.layout(shapes: eight, metrics: metrics, pointer: pointer, focus: 1)
      let extra = layout.length - Magnification.restLength(shapes: eight, metrics: metrics)
      #expect(abs(layout.start + extra / 2) < 1e-9)
      for (left, right) in zip(layout.slots, layout.slots.dropFirst()) {
        #expect(right.offset >= left.offset + left.length + metrics.spacing - 1e-9)
      }
    }
    let onTile = Magnification.layout(shapes: eight, metrics: metrics, pointer: centers[3], focus: 1)
    #expect(onTile.slots[3].size == 52 * 1.35)
  }

  @Test("the widest bar bounds every pointer position")
  func widest() {
    let extra = Magnification.maximumExtra(shapes: eight, metrics: metrics)
    #expect(extra > 52 * 0.35)
    for pointer in stride(from: 0.0, through: 500, by: 3) {
      let layout = Magnification.layout(shapes: eight, metrics: metrics, pointer: pointer, focus: 1)
      #expect(layout.length - Magnification.restLength(shapes: eight, metrics: metrics) <= extra + 1)
    }
  }

  @Test("a dock too long for the screen shrinks its icons to fit")
  func fitting() {
    let many = [TileShape](repeating: .app, count: 40)
    let icon = Magnification.fittingIcon(shapes: many, metrics: metrics, available: 1600)
    var fitted = metrics
    fitted.icon = icon
    #expect(icon < 52)
    #expect(Magnification.restLength(shapes: many, metrics: fitted) <= 1600)
    #expect(Magnification.fittingIcon(shapes: eight, metrics: metrics, available: 1600) == 52)
  }

  @Test("a widget takes the room of its icons and magnifies as a whole, keeping its ratio")
  func widget() {
    let shapes: [TileShape] = [.app, .tile(columns: 2), .app]
    #expect(Magnification.restWidth(.tile(columns: 2), metrics: metrics) == 110)
    let centers = Magnification.restCenters(shapes: shapes, metrics: metrics)
    #expect(centers == [36, 123, 210])
    let four = [TileShape](repeating: .app, count: 4)
    #expect(
      Magnification.restLength(shapes: shapes, metrics: metrics)
        == Magnification.restLength(shapes: four, metrics: metrics))
    let layout = Magnification.layout(shapes: shapes, metrics: metrics, pointer: centers[1], focus: 1)
    #expect(abs(layout.slots[1].length - 110 * 1.35) < 1e-9)
    #expect(abs(layout.slots[1].size - 52 * 1.35) < 1e-9)
    #expect(abs(layout.start + (layout.length - 246) / 2) < 1e-9)
    for (left, right) in zip(layout.slots, layout.slots.dropFirst()) {
      #expect(right.offset >= left.offset + left.length + metrics.spacing - 1e-9)
    }
  }

  @Test("widgets shrink with the icons when the dock is too long")
  func fittingWidgets() {
    let shapes = [TileShape](repeating: .tile(columns: 2), count: 20) + [.divider, .app]
    let icon = Magnification.fittingIcon(shapes: shapes, metrics: metrics, available: 1600)
    var fitted = metrics
    fitted.icon = icon
    #expect(icon < 52)
    #expect(Magnification.restLength(shapes: shapes, metrics: fitted) <= 1600)
  }

  @Test("without magnification nothing grows")
  func off() {
    var settings = DockSettings()
    settings.magnifies = false
    let layout = Magnification.layout(shapes: eight, metrics: settings.metrics(), pointer: 100, focus: 1)
    #expect(layout.slots.allSatisfy { $0.length == 52 })
    #expect(layout.start == 0)
  }
}
