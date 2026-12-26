// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI

/// Opens Apple's Activity Monitor.
@MainActor
enum ActivityMonitorApp {
  static func open() {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor")
    else { return }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
  }
}

/// A click on the CPU, memory or network widget shows Activity, as DockFix's Activity
/// widget does: in place of an edge island's pages, under the strip's widgets or over
/// the Dock's tile; Activity Monitor where the host has no room for it.
struct OpensActivity: ViewModifier {
  let model: MonitorModel
  let devices: DeviceBatteryModel
  let visibility: @MainActor (Bool) -> Void
  @Environment(\.showWidgetDetail) private var showDetail

  func body(content: Content) -> some View {
    // A button, not a tap gesture: in the islands' panels a tap missed the first click.
    Button(action: open) {
      content.contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(Text("Show Activity"))
  }

  private func open() {
    if let showDetail {
      showDetail(AnyView(MonitorActivityDetail(model: model, devices: devices, onVisible: visibility)))
    } else {
      ActivityMonitorApp.open()
    }
  }
}

/// DockFix's Activity view: the last minute of CPU, memory, the busiest apps, the
/// batteries of connected devices and Activity Monitor. While it is on screen Monitor
/// samples every second and reads the busiest apps, as with its popover open
/// (`onVisible`), and the devices are read as for the Devices widget: at once, every
/// minute and on a connection, only with Bluetooth already allowed (no prompt).
struct MonitorActivityDetail: View {
  let model: MonitorModel
  let devices: DeviceBatteryModel
  let onVisible: @MainActor (Bool) -> Void
  @Environment(\.widgetDetailIsWide) private var isWide

  var body: some View {
    Group {
      if isWide {
        HStack(alignment: .top, spacing: 16) {
          VStack(alignment: .leading, spacing: 10) {
            cpu
            memory
            deviceList
          }
          .frame(width: 210)
          VStack(alignment: .leading, spacing: 8) {
            apps
            activityMonitorButton
          }
        }
      } else {
        VStack(alignment: .leading, spacing: 10) {
          cpu
          memory
          apps
          deviceList
          activityMonitorButton
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .onAppear {
      onVisible(true)
      devices.viewerAppeared()
    }
    .onDisappear {
      onVisible(false)
      devices.viewerDisappeared()
    }
  }

  private var cpu: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .firstTextBaseline) {
        caption(Text("CPU, Last Minute"))
        Spacer(minLength: 4)
        Text(verbatim: model.cpuPercent.map { "\(Int($0.rounded()))%" } ?? "—")
          .font(.system(size: 15, weight: .semibold, design: .rounded))
          .monospacedDigit()
      }
      Sparkline(
        series: [Sparkline.Series(values: model.cpuHistory.elements, color: cpuColor, filled: true)],
        capacity: MonitorModel.historyCapacity, scale: 100
      )
      .frame(height: 34)
      .accessibilityHidden(true)
    }
  }

  private var cpuColor: Color {
    model.cpuPercent.map { GaugeLevel(usage: $0).color } ?? .green
  }

  private var memory: some View {
    let percent = MonitorFormat.usage(used: model.memoryUsedBytes, total: model.memoryTotalBytes)
    return VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .firstTextBaseline) {
        caption(Text("Memory"))
        Spacer(minLength: 4)
        if model.memoryTotalBytes > 0 {
          Text(verbatim: MonitorFormat.bytePair(model.memoryUsedBytes, model.memoryTotalBytes))
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
      }
      SegmentedMeter(
        fraction: (percent ?? 0) / 100, tint: percent.map { GaugeLevel(usage: $0).color } ?? .blue, height: 8)
    }
  }

  private var apps: some View {
    VStack(alignment: .leading, spacing: 4) {
      caption(Text("Busiest Apps"))
      if let apps = model.topApps {
        if apps.isEmpty {
          Text("Nothing busy right now.").font(.caption).foregroundStyle(.secondary)
        } else {
          // As many as fit whole: the island's column is narrower and shorter than the popover.
          FittingVStack(spacing: 4) {
            ForEach(apps) { TopAppRow(app: $0) }
          }
        }
      } else {
        Text("Measuring…").font(.caption).foregroundStyle(.secondary)
      }
    }
    .frame(maxHeight: .infinity, alignment: .top)
    .clipped()
  }

  /// Connected devices that report a battery; nothing while there are none.
  @ViewBuilder private var deviceList: some View {
    if !devices.devices.isEmpty {
      VStack(alignment: .leading, spacing: 4) {
        caption(Text("Devices"))
        ForEach(devices.devices.prefix(3)) { device in
          HStack(spacing: 6) {
            Image(systemName: device.kind.symbol).font(.system(size: 11)).frame(width: 16)
            Text(verbatim: device.name).font(.caption).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Text(verbatim: device.summary).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
              .lineLimit(1)
          }
          .accessibilityElement(children: .combine)
        }
      }
    }
  }

  private var activityMonitorButton: some View {
    Button(action: ActivityMonitorApp.open) {
      HStack(spacing: 3) {
        Text("Activity Monitor")
        Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .bold))
      }
      .font(.system(size: 11, weight: .semibold))
    }
    .buttonStyle(.plain)
    .foregroundStyle(.green)
  }

  private func caption(_ text: Text) -> some View {
    text.font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
  }
}
