// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import Observation
import SwiftUI

@MainActor
@Observable
final class SoundSettingsModel {
  var prefs = SoundPrefs() { didSet { if prefs != oldValue { onChange?(prefs) } } }
  @ObservationIgnored var onChange: ((SoundPrefs) -> Void)?
  /// Why the mute shortcut could not be registered, if it could not.
  var hotkeyProblem: String?
  /// Installed music apps; read when the page appears, not before.
  private(set) var installedApps: [MusicApp] = []

  func refreshInstalledApps() {
    let workspace = NSWorkspace.shared
    installedApps = MusicApp.known.filter {
      workspace.urlForApplication(withBundleIdentifier: $0.bundleID) != nil || $0.bundleID == prefs.alternativeBundleID
    }
  }
}

struct SoundSettingsView: View {
  @Bindable var model: SoundSettingsModel

  var body: some View {
    Form {
      Section {
        Toggle("Also switch the system effects output", isOn: $model.prefs.includeSystemEffects)
      } header: {
        Text("Output")
      } footer: {
        Text("Alerts and system sounds follow the output chosen in the menu.")
      }
      HeadphonesSection(headphones: $model.prefs.headphones, announces: $model.prefs.announcesHeadphones)
      Section {
        LabeledContent("Mute shortcut") {
          HotkeyRecorder(hotkey: $model.prefs.micMuteHotkey) { model.prefs.micMuteHotkey = nil }
        }
        if let problem = model.hotkeyProblem {
          Text(verbatim: problem).font(.caption).foregroundStyle(.orange)
        }
      } header: {
        Text("Microphone")
      } footer: {
        Text(
          """
          Mutes the input macOS records from, also inputs without a mute button (their input volume goes \
          to zero and comes back). The mute stays while Tsukumo is closed; turning Sound off gives the \
          microphone back. With Notch Island on, the notch says when it changes.
          """)
      }
      Section {
        Toggle("Block the Music app", isOn: $model.prefs.blockMusic)
        Picker("Open instead", selection: $model.prefs.alternativeBundleID) {
          Text("None").tag(String?.none)
          ForEach(model.installedApps) { app in
            Text(verbatim: app.name).tag(Optional(app.bundleID))
          }
        }
        .disabled(!model.prefs.blockMusic)
      } header: {
        Text("Music")
      } footer: {
        Text(
          "If Music starts on its own (play, headphones connected) it is quit right away. No permissions needed."
        )
      }
    }
    .formStyle(.grouped)
    .navigationTitle(Text("Sound"))
    .onAppear { model.refreshInstalledApps() }
  }
}

/// What happens to the speakers when headphones leave.
private struct HeadphonesSection: View {
  @Binding var headphones: HeadphonesGuard
  @Binding var announces: Bool

  var body: some View {
    Section {
      Toggle("Show a card when headphones connect", isOn: $announces)
      Picker("When headphones disconnect", selection: $headphones.action) {
        Text("Do nothing").tag(HeadphonesGuard.Action.off)
        Text("Lower the volume").tag(HeadphonesGuard.Action.lower)
        Text("Mute").tag(HeadphonesGuard.Action.mute)
      }
      if headphones.action == .lower {
        LabeledContent("Volume") {
          HStack {
            Slider(value: $headphones.level, in: 0.05...0.5, step: 0.05)
            Text(verbatim: "\(VolumeScale.percent(headphones.level))%")
              .monospacedDigit()
              .frame(width: 40, alignment: .trailing)
          }
        }
      }
    } header: {
      Text("Headphones")
    } footer: {
      Text(
        """
        When Bluetooth or wired headphones stop being the output (unplugged, out of the ears, switched off), \
        the speakers start quieter. A higher volume is lowered, never raised. When they become the output, \
        a card under the notch can switch back to the output before them. Choosing an output from \
        Tsukumo's menu does not count.
        """)
    }
  }
}
