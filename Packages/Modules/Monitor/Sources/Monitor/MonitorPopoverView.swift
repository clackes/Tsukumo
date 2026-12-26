// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI

/// Content of the Monitor popover: rings, CPU history, network, GPU and power, temperatures.
/// No continuous animation: the view redraws only when a sample arrives and only while
/// the panel is open. Rings and charts draw themselves on open; samples then update the
/// values without animating. An animated step at every sample (once a second) kept the
/// whole popover re-rendering at the display's rate: about 30% CPU against 4% without,
/// measured on 20 Dec 2026 (Debug build).
struct MonitorPopoverView: View {
  let model: MonitorModel
  /// Closes the panel after an action (opening Activity Monitor).
  var onDismiss: (() -> Void)?
  /// Off in Tsukumo's panel, where the tab already names the module.
  var showsHeader = true

  var body: some View {
    VStack(alignment: .leading, spacing: TsukumoTokens.Spacing.md) {
      if showsHeader {
        PopoverHeader(Text("Monitor"), symbol: "chart.bar.fill", tint: .green) { uptime }
      }
      gauges
      cpuSection
      topAppsSection
      networkSection
      if !MonitorFormat.powerEntries(model.power).isEmpty { powerSection }
      if !MonitorFormat.temperatureEntries(model.temperature).isEmpty { temperatureSection }
      ActivityMonitorRow(onOpen: onDismiss)
    }
  }

  // MARK: Header

  private var uptime: some View {
    let text = MonitorFormat.uptime(MonitorFormat.secondsSinceBoot())
    return Label(text, systemImage: "clock")
      .font(.caption)
      .foregroundStyle(.secondary)
      .monospacedDigit()
      .accessibilityLabel(Text("Up for \(text)"))
  }

  // MARK: Rings

  private var gauges: some View {
    PopoverSection(showsHeader ? nil : Text("System")) {
      Grid(alignment: .top, horizontalSpacing: TsukumoTokens.Spacing.sm, verticalSpacing: TsukumoTokens.Spacing.md) {
        GridRow {
          RingGauge(
            title: Text("CPU"), detail: cpuAverageDetail, percent: model.cpuPercent,
            level: model.cpuPercent.map { GaugeLevel(usage: $0) } ?? .normal)
          let memory = MonitorFormat.usage(used: model.memoryUsedBytes, total: model.memoryTotalBytes)
          RingGauge(
            title: Text("Memory"),
            detail: model.memoryTotalBytes > 0
              ? Text(verbatim: MonitorFormat.bytePair(model.memoryUsedBytes, model.memoryTotalBytes)) : nil,
            percent: memory, level: memory.map { GaugeLevel(usage: $0) } ?? .normal)
        }
        GridRow {
          let disk = MonitorFormat.usage(used: model.diskUsedBytes, total: model.diskTotalBytes)
          RingGauge(
            title: Text("Disk"),
            detail: model.diskTotalBytes > 0
              ? Text("\(MonitorFormat.bytes(model.diskTotalBytes &- model.diskUsedBytes)) free") : nil,
            percent: disk, level: disk.map { GaugeLevel(usage: $0) } ?? .normal)
          if let battery = model.battery {
            RingGauge(
              title: Text("Battery"), detail: Text(batteryState(battery)), percent: Double(battery.percentage),
              level: GaugeLevel(
                batteryPercent: battery.percentage, isPluggedIn: battery.state != .discharging),
              symbol: battery.state == .charging ? "bolt.fill" : nil)
          } else {
            NetworkTile(received: model.receivedBytesPerSecond, sent: model.sentBytesPerSecond)
          }
        }
      }
      .frame(maxWidth: .infinity)
    }
  }

  private var cpuAverageDetail: Text? {
    guard !model.cpuHistory.isEmpty else { return nil }
    let values = model.cpuHistory.elements
    let average = Int((values.reduce(0, +) / Double(values.count)).rounded())
    return Text("avg \(average)%")
  }

  private func batteryState(_ battery: BatteryReading) -> LocalizedStringKey {
    switch battery.state {
    case .charging: "Charging"
    case .full: "Fully charged"
    case .pluggedIn: "Plugged in"
    case .discharging: "On battery"
    }
  }

  // MARK: CPU

  private var cpuSection: some View {
    PopoverSection(Text("CPU, Last Minute")) {
      Sparkline(
        series: [Sparkline.Series(values: model.cpuHistory.elements, color: cpuColor, filled: true)],
        capacity: MonitorModel.historyCapacity, scale: 100
      )
      .frame(height: 38)
      .accessibilityHidden(true)
    }
  }

  private var cpuColor: Color {
    model.cpuPercent.map { GaugeLevel(usage: $0).color } ?? .green
  }

  // MARK: Busiest apps

  private var topAppsSection: some View {
    PopoverSection(Text("Busiest Apps")) {
      if let apps = model.topApps {
        if apps.isEmpty {
          Text("Nothing busy right now.").font(.caption).foregroundStyle(.secondary)
        } else {
          VStack(spacing: 4) {
            ForEach(apps) { TopAppRow(app: $0) }
          }
        }
      } else {
        Text("Measuring…").font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  // MARK: Network

  private var networkSection: some View {
    PopoverSection(Text("Network")) {
      HStack(spacing: TsukumoTokens.Spacing.md) {
        RateLabel(symbol: "arrow.down.circle.fill", color: .blue, rate: model.receivedBytesPerSecond)
        RateLabel(symbol: "arrow.up.circle.fill", color: .orange, rate: model.sentBytesPerSecond)
      }
      let history = model.networkHistory.elements
      // Scale shared by the two lines, with a minimum: with an idle network noise does not become a mountain.
      let peak = max(history.map { max($0.received, $0.sent) }.max() ?? 0, 10_000)
      Sparkline(
        series: [
          Sparkline.Series(values: history.map(\.received), color: .blue, filled: false),
          Sparkline.Series(values: history.map(\.sent), color: .orange, filled: false),
        ],
        capacity: MonitorModel.historyCapacity, scale: peak
      )
      .frame(height: 30)
      .accessibilityHidden(true)
      NetworkFacts(model: model)
    }
  }

  // MARK: GPU and power

  private var powerSection: some View {
    PopoverSection(Text("GPU and Power")) {
      HStack(spacing: TsukumoTokens.Spacing.sm) {
        ForEach(MonitorFormat.powerEntries(model.power), id: \.kind) { entry in
          ReadingChip(label: entry.label, symbol: entry.symbol, value: entry.value, tint: tint(of: entry))
            .help(help(for: entry))
        }
      }
    }
  }

  /// GPU coloured as the rings when busy; battery green while it charges.
  private func tint(of entry: PowerEntry) -> Color {
    switch entry.kind {
    case .gpu:
      let level = model.power?.gpuPercent.map { GaugeLevel(usage: $0) } ?? .normal
      return level == .normal ? .secondary : level.color
    case .mac: return .secondary
    case .battery: return (model.power?.batteryWatts ?? 0) >= 0.05 ? .green : .secondary
    }
  }

  private func help(for entry: PowerEntry) -> Text {
    switch entry.kind {
    case .gpu: return Text("Graphics processor in use")
    case .mac: return Text("What the whole Mac draws right now")
    case .battery:
      if let adapter = model.power?.adapterWatts {
        return Text("Into the battery (+) or out of it (−). Power adapter: \(adapter) W")
      }
      return Text("Into the battery (+) or out of it (−)")
    }
  }

  // MARK: Temperatures

  private var temperatureSection: some View {
    PopoverSection(Text("Temperature")) {
      HStack(spacing: TsukumoTokens.Spacing.sm) {
        ForEach(MonitorFormat.temperatureEntries(model.temperature), id: \.label) { entry in
          TemperatureChip(label: entry.label, symbol: entry.symbol, celsius: entry.value)
        }
      }
    }
  }
}

// MARK: - Components

/// Capacity ring: large value in the center, name below, detail in small type.
private struct RingGauge: View {
  let title: Text
  var detail: Text?
  let percent: Double?
  let level: GaugeLevel
  var symbol: String?

  private static let diameter: CGFloat = 64
  private static let line: CGFloat = 7
  /// On open the ring starts from zero and fills up.
  @State private var drawn = false

  /// The whole percent on show: the ring moves only when the number changes.
  private var shown: Int? { percent.map { Int(min(max($0, 0), 100).rounded()) } }
  private var fraction: Double { drawn ? Double(shown ?? 0) / 100 : 0 }

  var body: some View {
    VStack(spacing: TsukumoTokens.Spacing.xs) {
      ZStack {
        Circle().stroke(.primary.opacity(0.1), lineWidth: Self.line)
        Circle()
          .trim(from: 0, to: fraction)
          .stroke(level.color.gradient, style: StrokeStyle(lineWidth: Self.line, lineCap: .round))
          .rotationEffect(.degrees(-90))
          .opacity(fraction > 0 ? 1 : 0)
          // The spring fills the ring on open only; samples move it without animating.
          .animation(.spring(response: 0.6, dampingFraction: 0.82), value: drawn)
          .animation(.easeInOut(duration: 0.4), value: level)
        VStack(spacing: 0) {
          if let symbol {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(level.color)
          }
          HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(verbatim: percent.map { String(Int($0.rounded())) } ?? "—")
              .font(.system(size: 20, weight: .semibold, design: .rounded))
              .monospacedDigit()
            if percent != nil {
              Text(verbatim: "%").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            }
          }
        }
      }
      .frame(width: Self.diameter, height: Self.diameter)
      title.font(.caption.weight(.semibold))
      if let detail {
        detail.font(.caption2).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .combine)
    .onAppear { drawn = true }
  }
}

/// In place of the battery on Macs that do not have one: network speed in the same format.
private struct NetworkTile: View {
  let received: Double?
  let sent: Double?

  var body: some View {
    VStack(spacing: TsukumoTokens.Spacing.xs) {
      ZStack {
        Circle().stroke(.primary.opacity(0.1), lineWidth: 7)
        Image(systemName: "arrow.up.arrow.down")
          .font(.system(size: 20, weight: .semibold))
          .foregroundStyle(.blue)
      }
      .frame(width: 64, height: 64)
      Text("Network").font(.caption.weight(.semibold))
      VStack(spacing: 0) {
        Text(verbatim: "↓ " + (received.map { MonitorFormat.rate($0) } ?? "—"))
        Text(verbatim: "↑ " + (sent.map { MonitorFormat.rate($0) } ?? "—"))
      }
      .font(.caption2).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .combine)
  }
}

private struct RateLabel: View {
  let symbol: String
  let color: Color
  let rate: Double?

  var body: some View {
    HStack(spacing: TsukumoTokens.Spacing.xs) {
      Image(systemName: symbol).foregroundStyle(color)
      Text(verbatim: rate.map { MonitorFormat.rate($0) } ?? "—")
        .font(.callout.weight(.medium))
        .monospacedDigit()
        .lineLimit(1)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// A small capsule: symbol, label above and value below.
private struct ReadingChip: View {
  let label: String
  let symbol: String
  let value: String
  let tint: Color

  var body: some View {
    HStack(spacing: TsukumoTokens.Spacing.xs) {
      Image(systemName: symbol).font(.callout).foregroundStyle(tint)
        .animation(.easeInOut(duration: 0.4), value: tint)
      VStack(alignment: .leading, spacing: 0) {
        Text(verbatim: label).font(.caption2).foregroundStyle(.secondary)
        Text(verbatim: value)
          .font(.callout.weight(.semibold))
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
    }
    .padding(.horizontal, TsukumoTokens.Spacing.sm)
    .padding(.vertical, TsukumoTokens.Spacing.xs)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(.primary.opacity(0.06), in: Capsule())
    .accessibilityElement(children: .combine)
  }
}

private struct TemperatureChip: View {
  let label: String
  let symbol: String
  let celsius: Double

  var body: some View {
    ReadingChip(label: label, symbol: symbol, value: "\(Int(celsius.rounded()))°", tint: tint)
  }

  /// Hot sensor: orange from 70 °C, red from 85 °C.
  private var tint: Color {
    celsius >= 85 ? .red : celsius >= 70 ? .orange : .secondary
  }
}

/// Row at the bottom of the panel: opens Activity Monitor.
private struct ActivityMonitorRow: View {
  var onOpen: (() -> Void)?

  var body: some View {
    Button {
      open()
    } label: {
      HStack {
        Label("Open Activity Monitor", systemImage: "waveform.path.ecg.rectangle")
        Spacer(minLength: 0)
        Image(systemName: "arrow.up.forward.app").foregroundStyle(.secondary)
      }
      .font(.callout)
      .padding(.horizontal, TsukumoTokens.Spacing.sm)
      .padding(.vertical, TsukumoTokens.Spacing.sm)
      .contentShape(Rectangle())
      .modifier(HoverHighlight())
    }
    .buttonStyle(.plain)
  }

  private func open() {
    onOpen?()
    ActivityMonitorApp.open()
  }
}

/// The local address (a click copies it) and the traffic since startup.
private struct NetworkFacts: View {
  let model: MonitorModel
  @State private var copied = false

  var body: some View {
    HStack(spacing: TsukumoTokens.Spacing.sm) {
      if let address = model.localAddress {
        Button {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(address, forType: .string)
          copied = true
        } label: {
          Label {
            Text(verbatim: address).monospacedDigit()
          } icon: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
          }
        }
        .buttonStyle(.borderless)
        .help(Text("Copy the local IP address"))
        .accessibilityLabel(Text("Local IP address \(address), copy"))
      }
      Spacer(minLength: 0)
      if let received = model.totalReceivedBytes, let sent = model.totalSentBytes {
        Text("Total ↓\(MonitorFormat.total(received)) ↑\(MonitorFormat.total(sent))")
          .monospacedDigit()
          .foregroundStyle(.secondary)
          .help(Text("Traffic since the Mac started"))
      }
    }
    .font(.caption)
    .lineLimit(1)
  }
}

/// One busy app: icon, name and processor share (100% = one core).
/// One of the busiest apps: icon, name, share of the processor (popover, panel, Activity).
struct TopAppRow: View {
  let app: AppUsage

  var body: some View {
    HStack(spacing: TsukumoTokens.Spacing.sm) {
      Image(nsImage: AppIcons.icon(for: app))
        .resizable()
        .frame(width: 16, height: 16)
      Text(verbatim: app.name).font(.callout).lineLimit(1).truncationMode(.middle)
      Spacer(minLength: 0)
      Text(verbatim: "\(Int(app.cpuPercent.rounded()))%")
        .font(.callout.monospacedDigit())
        .foregroundStyle(GaugeLevel(usage: min(app.cpuPercent, 100)).color)
    }
    .accessibilityElement(children: .combine)
  }
}

/// App icons by path, kept while Monitor runs: the list redraws every second.
@MainActor
enum AppIcons {
  private static var cache: [String: NSImage] = [:]

  static func icon(for app: AppUsage) -> NSImage {
    if let icon = cache[app.id] { return icon }
    let icon =
      app.isApp
      ? NSWorkspace.shared.icon(forFile: app.id)
      : NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil) ?? NSImage()
    if cache.count > 200 { cache.removeAll() }
    cache[app.id] = icon
    return icon
  }
}
