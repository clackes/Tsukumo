// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import Testing

@testable import Dock

/// DockFix's live icon for Activity Monitor: the processor's history or the memory used.
@Suite("Activity Monitor's live icon")
@MainActor
struct DockActivityIconTests {
  @Test("the busy share between two readings, across a counter's wrap")
  func busy() {
    #expect(SystemLoad.busy(from: [0, 0, 0, 0], to: [30, 10, 60, 0]) == 0.4)
    #expect(SystemLoad.busy(from: [UInt32.max - 9, 0, 0, 0], to: [10, 0, 80, 0]) == 0.2)
    #expect(SystemLoad.busy(from: [1, 1, 1, 1], to: [1, 1, 1, 1]) == nil)
    #expect(SystemLoad.busy(from: [], to: [1, 2, 3, 4]) == nil)
  }

  @Test("this Mac answers")
  func readings() {
    #expect(SystemLoad.cpuTicks().count == 4)
    let used = SystemLoad.memoryUsed()
    #expect(used > 0 && used <= 1)
  }

  @Test("the history keeps the last twenty, within 0…1")
  func history() {
    var history = ActivityHistory()
    for value in 0..<30 { history.add(Double(value) / 10) }
    #expect(history.values.count == ActivityHistory.length)
    #expect(history.values.last == 1)
    #expect(history.values.first == 1)
  }

  @Test("the pictures: green columns on the right, a red gauge when nearly full")
  func pictures() throws {
    var history = ActivityHistory()
    history.add(1)
    let processor = try #require(ActivityIconArt.image(kind: .processor, history: history, memory: 0, pixels: 128))
    let full = try #require(ActivityIconArt.image(kind: .memory, history: history, memory: 0.95, pixels: 128))
    #expect(ActivityIconArt.image(kind: .appIcon, history: history, memory: 0, pixels: 128) == nil)
    // The newest column (the 20th of the inner width), halfway up.
    let column = try #require(color(in: processor, across: 99, down: 64))
    #expect(column.green > 0.7 && column.red < 0.4)
    let gauge = try #require(color(in: full, across: 64, down: 60))
    #expect(gauge.red > 0.8 && gauge.green < 0.4)
    #expect(ActivityIconArt.color(for: 0.5) == ActivityIconArt.green)
    #expect(ActivityIconArt.color(for: 0.75) == ActivityIconArt.yellow)
  }

  @Test("its own icon by default; a choice is kept")
  func settings() throws {
    #expect(DockSettings().activityIcon == .appIcon)
    var settings = DockSettings()
    settings.activityIcon = .memory
    #expect(try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings)).activityIcon == .memory)
    let odd = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"activityIcon": "fans"}"#.utf8))
    #expect(odd.activityIcon == .appIcon)
  }

  @Test("the sampler reads only while asked")
  func sampler() {
    let sampler = ActivityIconSampler()
    #expect(!sampler.isRunning)
    sampler.start {}
    #expect(sampler.isRunning)
    sampler.sample()
    sampler.stop()
    #expect(!sampler.isRunning)
    #expect(sampler.history.values.isEmpty)
  }

  /// A pixel's colour, `down` from the top.
  private func color(in image: CGImage, across: Int, down: Int) -> (red: Double, green: Double)? {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let color = rep.colorAt(x: across, y: down)?.usingColorSpace(.sRGB) else { return nil }
    return (Double(color.redComponent), Double(color.greenComponent))
  }
}
