// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import Testing

@testable import Dock

/// DockFix's GPU and Temperature icons for Activity Monitor.
@Suite("Activity Monitor's GPU and temperature icons")
@MainActor
struct DockActivitySensorsTests {
  @Test("the graphics processor's share, within 0…1; nothing when the driver does not say")
  func gpuStatistics() {
    #expect(SystemLoad.gpuBusy(in: ["Device Utilization %": NSNumber(value: 63)]) == 0.63)
    #expect(SystemLoad.gpuBusy(in: ["Device Utilization %": NSNumber(value: 140)]) == 1)
    #expect(SystemLoad.gpuBusy(in: ["Renderer Utilization %": NSNumber(value: 63)]) == nil)
  }

  @Test("the hottest sensor of the die, without the readings out of range")
  func sensors() {
    #expect(ProcessorThermometer.hottest([31.2, 44.8, -22, 300]) == 44.8)
    #expect(ProcessorThermometer.hottest([-22]) == nil)
    #expect(ProcessorThermometer.isProcessor("PMU tdie7"))
    #expect(!ProcessorThermometer.isProcessor("gas gauge battery"))
    #expect(!ProcessorThermometer.isProcessor("PMU tdev3"))
  }

  @Test("this Mac's answers are plausible, where it has any")
  func readings() {
    // On virtualized runners the driver's statistics and the sensors may be missing.
    if let busy = SystemLoad.gpuBusy() { #expect((0...1).contains(busy)) }
    if let celsius = ProcessorThermometer()?.read() { #expect(celsius > 0 && celsius < 130) }
  }

  @Test("degrees in the user's unit, a dash without a sensor")
  func degrees() {
    #expect(ActivityIconArt.degrees(52.4, locale: Locale(identifier: "it_IT")) == "52°")
    #expect(ActivityIconArt.degrees(50, locale: Locale(identifier: "en_US")) == "122°")
    #expect(ActivityIconArt.degrees(nil) == "—")
    #expect(ActivityIconArt.gaugeShare(celsius: nil) == 0)
    #expect(ActivityIconArt.gaugeShare(celsius: 120) == 1)
  }

  @Test("the pictures: the GPU's green columns, a gauge red from 90 °C and empty without a reading")
  func pictures() throws {
    var history = ActivityHistory()
    history.add(1)
    let gpu = try #require(ActivityIconArt.image(kind: .gpu, history: history, memory: 0, pixels: 128))
    let column = try color(in: gpu, across: 99, down: 64)
    #expect(column.greenComponent > 0.7 && column.redComponent < 0.4)
    let hot = try color(in: gauge(celsius: 95), across: 64, down: 60)
    #expect(hot.redComponent > 0.8 && hot.greenComponent < 0.4)
    let warm = try color(in: gauge(celsius: 75), across: 64, down: 60)
    #expect(warm.redComponent > 0.8 && warm.greenComponent > 0.6)
    let none = try color(in: gauge(celsius: nil), across: 64, down: 60)
    #expect(none.redComponent < 0.4 && none.greenComponent < 0.4)
  }

  @Test("each reading at its own pace, starting afresh on a change")
  func sampler() {
    #expect(ActivityIconSampler.interval(for: .gpu) == .seconds(2))
    #expect(ActivityIconSampler.interval(for: .temperature) == .seconds(10))
    let sampler = ActivityIconSampler()
    sampler.start {}
    sampler.kind = .temperature
    #expect(sampler.isRunning)
    #expect((sampler.celsius != nil) == (ProcessorThermometer()?.read() != nil))
    sampler.kind = .gpu
    #expect(sampler.celsius == nil)
    #expect(sampler.history.values.count == (SystemLoad.gpuBusy() == nil ? 0 : 1))
    sampler.kind = .processor
    #expect(sampler.history.values.isEmpty)
    sampler.stop()
    #expect(!sampler.isRunning)
    sampler.kind = .gpu
    #expect(!sampler.isRunning && sampler.history.values.isEmpty)
  }

  @Test("the choices are saved")
  func saved() throws {
    for kind in [DockActivityIcon.gpu, .temperature] {
      var settings = DockSettings()
      settings.activityIcon = kind
      #expect(try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(settings)).activityIcon == kind)
    }
  }

  private func gauge(celsius: Double?) throws -> CGImage {
    try #require(
      ActivityIconArt.image(
        kind: .temperature, history: ActivityHistory(), memory: 0, celsius: celsius, pixels: 128))
  }

  /// A pixel's colour, `down` from the top.
  private func color(in image: CGImage, across: Int, down: Int) throws -> NSColor {
    try #require(NSBitmapImageRep(cgImage: image).colorAt(x: across, y: down)?.usingColorSpace(.sRGB))
  }
}
