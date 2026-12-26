// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

/// Monitor's widgets for the islands (DESIGN.md §2.1.2). They read the model the
/// module already samples; while one is on screen the sampler goes to 1 s,
/// as with the popover open.
@MainActor
enum MonitorWidgets {
  private static func descriptor(
    _ id: String, _ name: String, _ symbol: String, _ sizes: [WidgetSize], _ moduleID: String
  ) -> WidgetDescriptor {
    WidgetDescriptor(id: id, nameKey: name, symbol: symbol, sizes: sizes, moduleID: moduleID)
  }

  /// `viewers` reports the Activity view that the CPU, memory and network widgets open
  /// on a click (`OpensActivity`), and a temperature widget always on screen in the
  /// Dock, for which the sensors are read slowly.
  static func register(
    model: MonitorModel, devices: DeviceBatteryModel, context: ModuleContext,
    visibility: @escaping @MainActor (WidgetPresentation, Bool) -> Void,
    viewers: @escaping @MainActor (MonitorViewer, Bool) -> Void
  ) {
    let moduleID = context.moduleID
    context.widgets.register(
      descriptor("monitor.devices", "Devices", "airpods", [.wide, .large], moduleID), in: context.resources
    ) { size in
      DevicesWidgetView(size: size, model: devices)
    }
    let entries: [(WidgetDescriptor, MonitorWidgetKind)] = [
      (descriptor("monitor.cpu", "CPU", "cpu", [.wide, .small], moduleID), .cpu),
      (descriptor("monitor.memory", "Memory", "memorychip", [.wide, .small], moduleID), .memory),
      (descriptor("monitor.disk", "Disk", "internaldrive", [.wide, .small], moduleID), .disk),
      (descriptor("monitor.battery", "Battery", "battery.75percent", [.wide, .small], moduleID), .battery),
      (descriptor("monitor.network", "Network", "arrow.up.arrow.down", [.wide], moduleID), .network),
      (
        descriptor("monitor.temperature", "Temperature", "thermometer.medium", [.wide, .small], moduleID), .temperature
      ),
      (
        descriptor("monitor.diskActivity", "Disk Activity", "externaldrive.badge.timemachine", [.wide], moduleID),
        .diskActivity
      ),
    ]
    let activity: @MainActor (Bool) -> Void = { viewers(.activity, $0) }
    let dockTemperature: @MainActor (Bool) -> Void = { viewers(.dockTemperature, $0) }
    for (descriptor, kind) in entries {
      let temperature = kind == .temperature ? dockTemperature : nil
      context.widgets.register(descriptor, in: context.resources) { size in
        let view = MonitorWidgetView(
          kind: kind, size: size, model: model, visibility: visibility, temperatureVisibility: temperature)
        if kind.opensActivity {
          view.modifier(OpensActivity(model: model, devices: devices, visibility: activity))
        } else {
          view
        }
      }
    }
  }
}

/// What else a widget puts on screen: the Activity view it opened, or itself as a
/// temperature widget inside the Dock.
enum MonitorViewer {
  case activity, dockTemperature
}

enum MonitorWidgetKind {
  case cpu, memory, disk, battery, network
  /// The processor's hottest sensor, as DockFix's Activity tile can show.
  case temperature
  /// Disk reads and writes per second, DockFix's disk activity.
  case diskActivity

  /// A click shows Activity: the busiest apps explain these, as in DockFix's widget.
  var opensActivity: Bool {
    switch self {
    case .cpu, .memory, .network: true
    case .disk, .battery, .temperature, .diskActivity: false
    }
  }

  /// Two rates on one line, in a smaller type.
  var showsRates: Bool { self == .network || self == .diskActivity }
}

/// The word above a widget's value, as on Swivora's tiles ("Moderate", "Getting full",
/// "Good"). Pure, so it is tested.
enum MonitorWidgetStatus: Equatable {
  case light, moderate, high, veryHigh
  case plentyOfRoom, gettingFull, almostFull
  case good, charging, gettingLow, low
  case cool, warm, hot, veryHot

  /// `percent` is the usage (CPU, memory, disk used), the battery's charge, or the
  /// processor's temperature in degrees Celsius.
  init?(kind: MonitorWidgetKind, percent: Double, isCharging: Bool = false) {
    switch kind {
    case .cpu:
      self = percent < 25 ? .light : (percent < 60 ? .moderate : (percent < 85 ? .high : .veryHigh))
    case .memory:
      self = percent < 60 ? .moderate : (percent < 85 ? .high : .veryHigh)
    case .disk:
      self = percent < 75 ? .plentyOfRoom : (percent < 90 ? .gettingFull : .almostFull)
    case .battery:
      if isCharging {
        self = .charging
      } else {
        self = percent >= 40 ? .good : (percent >= 15 ? .gettingLow : .low)
      }
    case .temperature:
      self = percent < 50 ? .cool : (percent < 70 ? .warm : (percent < 90 ? .hot : .veryHot))
    case .network, .diskActivity:
      return nil
    }
  }

  var text: LocalizedStringKey {
    switch self {
    case .light: "Light"
    case .moderate: "Moderate"
    case .high: "High"
    case .veryHigh: "Very high"
    case .plentyOfRoom: "Plenty of room"
    case .gettingFull: "Getting full"
    case .almostFull: "Almost full"
    case .good: "Good"
    case .charging: "Charging"
    case .gettingLow: "Getting low"
    case .low: "Low"
    case .cool: "Cool"
    case .warm: "Warm"
    case .hot: "Hot"
    case .veryHot: "Very hot"
    }
  }
}

private struct MonitorWidgetView: View {
  let kind: MonitorWidgetKind
  let size: WidgetSize
  let model: MonitorModel
  let visibility: @MainActor (WidgetPresentation, Bool) -> Void
  var temperatureVisibility: (@MainActor (Bool) -> Void)?
  @Environment(\.widgetPresentation) private var presentation

  var body: some View {
    WidgetTile(symbol: symbol, title: title, tint: tint) {
      // A 1×1 tile has room for the status word only with a lower bar and a smaller value.
      let wide = size.columns > 1
      VStack(alignment: .leading, spacing: wide ? 2 : 1) {
        if let status {
          Text(status.text)
            .font(wide ? .caption2 : .system(size: 8.5, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        Text(verbatim: value)
          .font(.system(size: kind.showsRates ? 15 : (wide ? 22 : 17), weight: .semibold, design: .rounded))
          .monospacedDigit()
          .contentTransition(.numericText())
          .lineLimit(1)
          .minimumScaleFactor(0.6)
        if let fraction {
          SegmentedMeter(fraction: fraction, tint: tint, segments: wide ? 18 : 8, height: wide ? 14 : 7)
        }
        if size.columns > 1, let detail {
          Text(verbatim: detail).font(.caption2).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
        }
      }
    }
    .accessibilityElement(children: .combine)
    .onAppear {
      visibility(presentation, true)
      if presentation == .ambient { temperatureVisibility?(true) }
      if kind == .diskActivity { model.diskActivity.watch(true) }
    }
    .onDisappear {
      visibility(presentation, false)
      if presentation == .ambient { temperatureVisibility?(false) }
      if kind == .diskActivity { model.diskActivity.watch(false) }
    }
  }

  private var title: Text {
    switch kind {
    case .cpu: Text("CPU")
    case .memory: Text(size.columns > 1 ? "Memory" : "RAM")
    case .disk: Text("Disk")
    case .battery: Text("Battery")
    case .network: Text("Network")
    case .temperature: Text(size.columns > 1 ? "Temperature" : "Temp.")
    case .diskActivity: Text("Disk Activity")
    }
  }

  private var symbol: String {
    switch kind {
    case .cpu: "cpu"
    case .memory: "memorychip"
    case .disk: "internaldrive"
    case .battery: model.battery?.state == .charging ? "battery.100percent.bolt" : "battery.75percent"
    case .network: "arrow.up.arrow.down"
    case .temperature: "thermometer.medium"
    case .diskActivity: "externaldrive.badge.timemachine"
    }
  }

  /// Usage 0–100, or battery charge.
  private var percent: Double? {
    switch kind {
    case .cpu: model.cpuPercent
    case .memory: MonitorFormat.usage(used: model.memoryUsedBytes, total: model.memoryTotalBytes)
    case .disk: MonitorFormat.usage(used: model.diskUsedBytes, total: model.diskTotalBytes)
    case .battery: model.battery.map { Double($0.percentage) }
    case .temperature: model.temperature?.cpu
    case .network, .diskActivity: nil
    }
  }

  private var level: GaugeLevel? {
    guard let percent else { return nil }
    if kind == .battery {
      return GaugeLevel(batteryPercent: Int(percent), isPluggedIn: model.battery?.state != .discharging)
    }
    if kind == .temperature { return GaugeLevel(celsius: percent) }
    return GaugeLevel(usage: percent)
  }

  private var tint: Color {
    switch level {
    case .critical: .red
    case .warning: .orange
    default: kind == .battery ? .green : .blue
    }
  }

  private var fraction: Double? { percent.map { $0 / 100 } }

  private var value: String {
    switch kind {
    case .network:
      let down = model.receivedBytesPerSecond.map { MonitorFormat.rate($0) } ?? "—"
      let up = model.sentBytesPerSecond.map { MonitorFormat.rate($0) } ?? "—"
      return "↓ \(down)   ↑ \(up)"
    case .memory where size.columns > 1: return MonitorFormat.bytes(model.memoryUsedBytes)
    case .disk where size.columns > 1:
      return MonitorFormat.bytes(model.diskTotalBytes &- min(model.diskUsedBytes, model.diskTotalBytes))
    case .temperature: return model.temperature?.cpu.map(MonitorFormat.degrees) ?? "—"
    case .diskActivity:
      let read = model.diskActivity.readPerSecond.map { MonitorFormat.rate($0) } ?? "—"
      let written = model.diskActivity.writtenPerSecond.map { MonitorFormat.rate($0) } ?? "—"
      return "R \(read)   W \(written)"
    default: return percent.map { "\(Int($0.rounded()))%" } ?? "—"
    }
  }

  private var status: MonitorWidgetStatus? {
    percent.flatMap { MonitorWidgetStatus(kind: kind, percent: $0, isCharging: model.battery?.state == .charging) }
  }

  private var detail: String? {
    switch kind {
    case .memory: "of \(MonitorFormat.bytes(model.memoryTotalBytes))"
    case .disk: "free of \(MonitorFormat.bytes(model.diskTotalBytes))"
    case .temperature: MonitorFormat.otherTemperatures(model.temperature)
    default: nil
    }
  }
}

extension MonitorFormat {
  /// The battery's and the disk's, under the processor's in the temperature widget:
  /// "Batt. 31° · SSD 38°"; nil without either.
  static func otherTemperatures(_ reading: TemperatureReading?) -> String? {
    let parts = temperatureParts(TemperatureReading(battery: reading?.battery, storage: reading?.storage))
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }
}
