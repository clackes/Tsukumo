// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

/// Sound's widgets for the islands (DESIGN.md §2.1.2): main volume with the
/// output, and per-app volumes. They use the module's model; while one is on
/// screen the list of apps playing is kept current, as with the popover open.
@MainActor
enum SoundWidgets {
  static func register(audio: SoundModel, context: ModuleContext, visibility: @escaping @MainActor (Bool) -> Void) {
    let moduleID = context.moduleID
    context.widgets.register(
      WidgetDescriptor(
        id: "sound.volume", nameKey: "Volume", symbol: "speaker.wave.2.fill", sizes: [.wide, .large],
        moduleID: moduleID),
      in: context.resources
    ) { size in
      VolumeWidget(model: audio, size: size)
        .onAppear { visibility(true) }
        .onDisappear { visibility(false) }
    }
    context.widgets.register(
      WidgetDescriptor(
        id: "sound.apps", nameKey: "App Volume", symbol: "slider.horizontal.3", sizes: [.large],
        moduleID: moduleID),
      in: context.resources
    ) { _ in
      AppVolumeWidget(model: audio)
        .onAppear { visibility(true) }
        .onDisappear { visibility(false) }
    }
  }
}

private struct VolumeWidget: View {
  @Bindable var model: SoundModel
  let size: WidgetSize

  var body: some View {
    WidgetTile(symbol: model.statusSymbol, title: Text("Volume"), tint: .pink) {
      VStack(alignment: .leading, spacing: 6) {
        if let volume = model.volume {
          HStack(spacing: 6) {
            Button {
              model.toggleMute()
            } label: {
              Image(systemName: model.isMuted == true ? "speaker.slash.fill" : "speaker.fill")
                .frame(width: 18)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(model.isMuted == true ? "Unmute" : "Mute"))
            Slider(value: Binding(get: { volume }, set: { model.setVolume($0) }), in: 0...1)
              .controlSize(.small)
              .tint(.pink)
          }
        } else {
          Text("This output has no volume control.").font(.caption2).foregroundStyle(.secondary)
        }
        if size.rows > 1 {
          ForEach(model.devices.prefix(4)) { device in
            Button {
              model.select(device)
            } label: {
              HStack(spacing: 6) {
                Image(systemName: device.id == model.defaultID ? "checkmark.circle.fill" : "circle")
                  .foregroundStyle(device.id == model.defaultID ? .pink : .secondary)
                Text(verbatim: device.name).lineLimit(1)
                Spacer(minLength: 0)
              }
              .font(.caption)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        } else if let name = model.devices.first(where: { $0.id == model.defaultID })?.name {
          Text(verbatim: name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
      }
    }
  }
}

private struct AppVolumeWidget: View {
  @Bindable var model: SoundModel

  var body: some View {
    WidgetTile(symbol: "slider.horizontal.3", title: Text("App Volume"), tint: .pink) {
      VStack(alignment: .leading, spacing: 6) {
        if model.runningAudioProcesses.isEmpty {
          Text("No app is playing.").font(.caption).foregroundStyle(.secondary)
        }
        ForEach(model.runningAudioProcesses.prefix(4)) { process in
          HStack(spacing: 6) {
            AppIcon(bundleID: process.bundleID).frame(width: 16, height: 16)
            Slider(
              value: Binding(
                get: { model.processVolume(for: process) }, set: { model.setProcessVolume($0, for: process) }),
              in: 0...1
            )
            .controlSize(.mini)
            .tint(.pink)
            .disabled(!model.mixerAvailable || model.mixerBlocked)
            .accessibilityLabel(Text(verbatim: process.name))
          }
        }
        if model.mixerBlocked {
          Text("Needs System Audio Recording permission.").font(.caption2).foregroundStyle(.orange)
        }
      }
    }
  }
}

private struct AppIcon: View {
  let bundleID: String?

  var body: some View {
    if let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
      Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
    } else {
      Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
    }
  }
}
