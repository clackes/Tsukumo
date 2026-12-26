// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

/// Settings → Monitor: current values, the menu bar readouts and the alerts.
struct MonitorSettingsView: View {
  let model: MonitorModel?
  let alerts: SystemAlerts?
  @Bindable var batteryWarning: BatteryWarning
  @Bindable var readouts: ReadoutChoice
  let onVisibility: (Bool) -> Void

  var body: some View {
    Form {
      Section {
        LabeledContent("Processor", value: model?.cpuStatus ?? String(localized: "Waiting for the first sample"))
        LabeledContent("Memory", value: memory)
        LabeledContent("Network received", value: rate(model?.receivedBytesPerSecond))
        LabeledContent("Network sent", value: rate(model?.sentBytesPerSecond))
        LabeledContent("Startup disk", value: disk)
        LabeledContent("Battery", value: battery)
        if let value = model?.power?.gpuPercent {
          LabeledContent("Graphics processor", value: "\(Int(value.rounded()))%")
        }
        if let value = model?.power?.systemWatts {
          LabeledContent("Power draw", value: MonitorFormat.watts(value))
        }
        if let value = model?.power?.batteryWatts {
          LabeledContent("Battery power", value: MonitorFormat.watts(value, signed: true))
        }
        if let value = model?.power?.adapterWatts {
          LabeledContent("Power adapter", value: "\(value) W")
        }
        if let value = model?.temperature?.cpu {
          LabeledContent("Processor temperature", value: MonitorFormat.degrees(value))
        }
        if let value = model?.temperature?.battery {
          LabeledContent("Battery temperature", value: MonitorFormat.degrees(value))
        }
        if let value = model?.temperature?.storage {
          LabeledContent("Disk temperature", value: MonitorFormat.degrees(value))
        }
      } header: {
        Text("System")
      } footer: {
        Text("Temperatures, graphics and power are read only while this page or the Monitor panel is open.")
      }
      Section {
        Toggle("Processor", isOn: $readouts.readouts.cpu)
        Toggle("Graphics processor", isOn: $readouts.readouts.gpu)
        Toggle("Memory", isOn: $readouts.readouts.memory)
        Toggle("Network", isOn: $readouts.readouts.network)
        if model?.battery != nil || readouts.readouts.battery {
          Toggle("Battery", isOn: $readouts.readouts.battery)
        }
      } header: {
        Text("Menu Bar")
      } footer: {
        Text(
          """
          What the Monitor item shows next to its icon. The item is redrawn only when a value it shows \
          changes; network changes the most, so it costs a little more.
          """)
      }
      if let alerts {
        Section {
          Toggle(
            "Memory running low",
            isOn: Binding(get: { alerts.preferences.memory }, set: { alerts.preferences.memory = $0 }))
          Toggle(
            "Mac running hot",
            isOn: Binding(get: { alerts.preferences.heat }, set: { alerts.preferences.heat = $0 }))
          Toggle("Battery at 20% and 10%", isOn: $batteryWarning.isOn)
          Toggle(
            "Disk space under 10 GB",
            isOn: Binding(get: { alerts.preferences.disk }, set: { alerts.preferences.disk = $0 }))
          Toggle(
            "Processor busy for two minutes",
            isOn: Binding(get: { alerts.preferences.cpu }, set: { alerts.preferences.cpu = $0 }))
        } header: {
          Text("Alerts")
        } footer: {
          Text(
            """
            Shown beside the notch with Notch Island on, otherwise as a pill at the bottom of the screen. \
            The battery warning is the same switch as in Notch Island. \
            Memory, heat and battery come from system events; disk and processor use the values the Monitor \
            item already reads, so they work while it is in the menu bar. None of them adds work of its own. \
            The processor alert names the busiest app.
            """)
        }
      }
    }
    .formStyle(.grouped)
    .navigationTitle(Text("Monitor"))
    .onAppear { onVisibility(true) }
    .onDisappear { onVisibility(false) }
  }

  private var memory: String {
    guard let model else { return "—" }
    return MonitorFormat.bytePair(model.memoryUsedBytes, model.memoryTotalBytes)
  }

  private var disk: String {
    guard let model else { return "—" }
    return MonitorFormat.bytePair(model.diskUsedBytes, model.diskTotalBytes)
  }

  private var battery: String {
    guard let battery = model?.battery else { return String(localized: "Unavailable") }
    let state =
      switch battery.state {
      case .charging: String(localized: "Charging")
      case .full: String(localized: "Fully charged")
      case .pluggedIn: String(localized: "Plugged in")
      case .discharging: String(localized: "On battery")
      }
    return "\(battery.percentage)% · \(state)"
  }

  private func rate(_ value: Double?) -> String {
    guard let value else { return "—" }
    return MonitorFormat.rate(value)
  }
}
