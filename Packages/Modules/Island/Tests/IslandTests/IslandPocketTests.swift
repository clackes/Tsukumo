// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import SwiftUI
import Testing

@testable import Island

/// NotchNook's Pocket: a shake while dragging files opens a floating shelf.
@Suite("Pocket")
@MainActor
struct IslandPocketTests {
  /// Feeds a back-and-forth of `width` points, `strokes` times, a stroke every `pace`
  /// seconds, in 5-point steps; true if it counted as a shake.
  private func shakes(width: Double, strokes: Int, pace: TimeInterval, sensitivity: Double = 1) -> Bool {
    var shake = PointerShake(sensitivity: sensitivity)
    var position = 500.0
    var time = 0.0
    var direction = 1.0
    let steps = Int(width / 5)
    for _ in 0..<strokes {
      for _ in 0..<steps {
        position += 5 * direction
        time += pace / Double(steps)
        if shake.feed(along: position, at: time) { return true }
      }
      direction = -direction
    }
    return false
  }

  @Test("four quick strokes shake; slow or short ones do not")
  func shaking() {
    #expect(shakes(width: 60, strokes: 4, pace: 0.12))
    #expect(!shakes(width: 60, strokes: 3, pace: 0.12))
    #expect(!shakes(width: 60, strokes: 6, pace: 0.6))
    #expect(!shakes(width: 30, strokes: 6, pace: 0.1))
    #expect(shakes(width: 30, strokes: 4, pace: 0.1, sensitivity: 2))
    #expect(!shakes(width: 50, strokes: 4, pace: 0.1, sensitivity: 0))
    #expect(PointerShake(sensitivity: 5).minTravel == 20)
  }

  @Test("one drag in one direction never shakes")
  func straight() {
    var shake = PointerShake()
    var shook = false
    for step in 0..<200 where shake.feed(along: Double(step) * 4, at: Double(step) * 0.005) {
      shook = true
    }
    #expect(!shook)
  }

  @Test("files are kept once, up to eight; removing one keeps the rest")
  func files() {
    let model = PocketModel()
    let urls = (0..<10).map { URL(fileURLWithPath: "/tmp/pocket-\($0).txt") }
    model.add(Array(urls.prefix(2)) + [urls[0]])
    #expect(model.items.map(\.url) == Array(urls.prefix(2)))
    model.add(urls)
    #expect(model.items.count == PocketModel.limit)
    let first = model.items[0]
    model.remove(first.id)
    #expect(model.items.count == PocketModel.limit - 1)
    #expect(!model.items.contains(first))
  }

  @Test("it opens on the pointer, inside the screen")
  func placement() {
    let visible = CGRect(x: 0, y: 0, width: 1440, height: 870)
    let size = PocketController.size
    #expect(
      PocketController.frame(around: CGPoint(x: 700, y: 400), in: visible)
        == CGRect(x: 700 - size.width / 2, y: 400 - size.height / 2, width: size.width, height: size.height))
    let corner = PocketController.frame(around: CGPoint(x: 5, y: 865), in: visible)
    #expect(corner.minX == 0)
    #expect(corner.maxY == 870)
  }

  @Test("off by default")
  func defaults() {
    #expect(!IslandModel().pocketEnabled)
    #expect(IslandModel().pocketSensitivity == 1)
  }

  @Test("empty and with files, it renders")
  func renders() throws {
    let model = PocketModel()
    let empty = ImageRenderer(content: PocketContent(model: model, isTargeted: false) {})
    #expect(try #require(empty.cgImage).width > 0)
    model.add([URL(fileURLWithPath: "/System/Applications/Music.app"), URL(fileURLWithPath: "/tmp")])
    let full = ImageRenderer(content: PocketContent(model: model, isTargeted: true) {})
    #expect(try #require(full.cgImage).width > 0)
  }
}
