// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

/// Batteries as rings, as on Swivora's Overview page (DESIGN.md §2.1.8): the Mac first,
/// then AirPods, keyboards, mice and trackpads that are connected. 2×2 adds a row per
/// device with every part ("L 80 · R 75 · Case 60").
struct DevicesWidgetView: View {
  let size: WidgetSize
  let model: DeviceBatteryModel

  var body: some View {
    let rings = BatteryRing.rings(mac: model.mac, devices: model.devices)
    VStack(alignment: .leading, spacing: 8) {
      if rings.isEmpty, !offersBluetooth {
        Text("No device with a battery is connected.")
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      } else {
        HStack(spacing: 0) {
          ForEach(rings.prefix(4)) { ring in
            BatteryRingView(ring: ring).frame(maxWidth: .infinity)
          }
          if offersBluetooth, rings.count < 4 {
            bluetoothRing.frame(maxWidth: .infinity)
          }
        }
      }
      if size.rows > 1 {
        ForEach(model.devices.prefix(3)) { DeviceRow(device: $0) }
        if model.bluetoothDenied {
          Text("For AirPods, allow Bluetooth for Tsukumo in Privacy & Security.")
            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: listsDevices ? .top : .center)
    .modifier(WidgetSurface())
    .onAppear { model.viewerAppeared() }
    .onDisappear { model.viewerDisappeared() }
  }

  /// 2×2 with devices: rings above, rows below. Otherwise the rings are centred.
  private var listsDevices: Bool { size.rows > 1 && !model.devices.isEmpty }

  /// AirPods need the Bluetooth permission; keyboards and mice do not. Until it is
  /// asked, an empty ring offers it (macOS asks only after this click).
  private var offersBluetooth: Bool {
    model.knowsBluetoothAccess && !model.bluetoothAllowed && !model.bluetoothDenied
  }

  private var bluetoothRing: some View {
    Button {
      model.requestBluetooth()
    } label: {
      VStack(spacing: 4) {
        Circle()
          .strokeBorder(.white.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
          .overlay(Image(systemName: "airpods").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary))
          .frame(width: BatteryRingView.diameter, height: BatteryRingView.diameter)
        Text("AirPods…").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.green).lineLimit(1)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(Text("Show AirPods…"))
    .accessibilityLabel(Text("Show AirPods…"))
  }
}

private struct BatteryRingView: View {
  let ring: BatteryRing
  static let diameter: CGFloat = 32
  private static let width: CGFloat = 3.5

  var body: some View {
    VStack(spacing: 4) {
      ZStack {
        Circle().stroke(.white.opacity(0.14), lineWidth: Self.width)
        Circle()
          .trim(from: 0, to: CGFloat(min(max(ring.level, 0), 100)) / 100)
          .stroke(color, style: StrokeStyle(lineWidth: Self.width, lineCap: .round))
          .rotationEffect(.degrees(-90))
        Image(systemName: ring.symbol).font(.system(size: 12, weight: .medium))
      }
      .padding(Self.width / 2)
      .frame(width: Self.diameter, height: Self.diameter)
      HStack(spacing: 1) {
        if ring.charging { Image(systemName: "bolt.fill").font(.system(size: 7, weight: .bold)) }
        Text(verbatim: "\(ring.level)%").font(.system(size: 10, weight: .semibold)).monospacedDigit()
      }
      .foregroundStyle(.secondary)
      .lineLimit(1)
    }
    .help(Text(verbatim: ring.name))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: ring.name))
    .accessibilityValue(Text(verbatim: "\(ring.level)%"))
  }

  private var color: Color {
    if ring.level <= 20 { return .red }
    return ring.charging ? .green : .white
  }
}

private struct DeviceRow: View {
  let device: DeviceBattery

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: device.kind.symbol).font(.caption).frame(width: 16)
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: device.name).font(.caption.weight(.medium)).lineLimit(1)
        Text(verbatim: device.summary).font(.caption2).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .combine)
  }
}
