// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

/// Settings → Dock: one page in five parts (`DockSettingsTab`).
struct DockSettingsView: View {
  let module: DockModule
  @AppStorage("dockSettingsTab") private var tab = DockSettingsTab.look
  @State var preferences = DockSettings()
  @State var status = DockModule.SystemDockStatus.shown
  @State var widgets: [DockModule.WidgetRow] = []
  @State var addable: [WidgetDescriptor] = []
  /// After "Use DockFix's Dock": how many of its items had no match (-1: unreadable).
  @State var dockFixSkipped: Int?

  var body: some View {
    Form {
      Section {
        Picker("Show", selection: $tab) {
          ForEach(DockSettingsTab.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
      }
      switch tab {
      case .look: look
      case .behavior: behavior
      case .apps: apps
      case .widgets: widgetsTab
      case .profiles: DockProfilesSection(module: module)
      }
    }
    .formStyle(.grouped)
    .navigationTitle(Text("Dock"))
    .onAppear {
      preferences = module.preferences
      status = module.systemDockStatus
      reloadWidgets()
    }
    .onChange(of: preferences) { _, new in
      module.apply(new)
      status = module.systemDockStatus
    }
    .onReceive(NotificationCenter.default.publisher(for: DockModule.preferencesChanged)) { _ in
      // Changed from the dock's menus or by a profile switch.
      if preferences != module.preferences { preferences = module.preferences }
      reloadWidgets()
    }
  }

  func reloadWidgets() {
    widgets = module.widgetRows
    addable = module.addableWidgets
  }
}

/// Labels and the slider row, outside the view's body.
extension DockSettingsView {
  /// Auto-hide's sensitivity, delays and speeds, as DockFix's sliders.
  var autoHideSliders: some View {
    Group {
      slider(
        "Reveal sensitivity", value: $preferences.revealSensitivity, range: DockSettings.sensitivityRange, step: 1
      ) {
        Text(verbatim: String(format: "%.0f pt", $0))
      }
      slider(
        "Delay before it shows", value: $preferences.revealDelay, range: DockSettings.revealDelayRange, step: 0.05
      ) {
        Self.delayLabel($0)
      }
      slider("Delay before it hides", value: $preferences.hideDelay, range: DockSettings.hideDelayRange, step: 0.1) {
        Self.delayLabel($0)
      }
      slider("Speed when it shows", value: $preferences.revealSpeed, range: DockSettings.speedRange, step: 0.25) {
        Self.speedLabel($0)
      }
      slider("Speed when it hides", value: $preferences.hideSpeed, range: DockSettings.speedRange, step: 0.25) {
        Self.speedLabel($0)
      }
    }
    .disabled(!preferences.autoHides)
  }

  static func speedLabel(_ speed: Double) -> Text {
    speed >= DockSettings.speedRange.upperBound ? Text("Instant") : Text(verbatim: String(format: "%.2f×", speed))
  }

  static func positionLabel(_ position: Double) -> Text {
    switch position {
    case ..<0.01: Text("Start")
    case 0.49...0.51: Text("Center")
    case 0.99...: Text("End")
    default: Text(verbatim: "\(Int((position * 100).rounded()))%")
    }
  }

  static func delayLabel(_ seconds: Double) -> Text {
    seconds < 0.01 ? Text("None") : Text(verbatim: String(format: "%.2f s", seconds))
  }

  func slider(
    _ title: LocalizedStringKey, value: Binding<Double>, range: ClosedRange<Double>, step: Double,
    label: @escaping (Double) -> Text
  ) -> some View {
    DockSlider(title: title, value: value, range: range, step: step, label: label)
  }
}

/// Settings → Dock → Widgets: DockFix's Now Playing options.
struct DockNowPlayingRows: View {
  @Binding var preferences: DockSettings

  var body: some View {
    Toggle("Sound levels in Now Playing, not the progress", isOn: $preferences.nowPlayingLevels)
    Toggle("Progress line in Now Playing", isOn: $preferences.nowPlayingProgress)
      .disabled(preferences.nowPlayingLevels)
    Toggle("Slide long titles in Now Playing", isOn: $preferences.nowPlayingScrolls)
    Picker("Now Playing", selection: $preferences.nowPlayingGlass) {
      Text("Album Colors").tag(false)
      Text("Glass").tag(true)
    }
    Picker("Music app when nothing plays", selection: $preferences.musicApp) {
      Text("Automatic").tag(MusicApp.automatic)
      Text(verbatim: "Music").tag(MusicApp.music)
      Text(verbatim: "Spotify").tag(MusicApp.spotify)
    }
    Toggle("Floating player", isOn: $preferences.floatingPlayer.isOpen)
      .help(Text("Now Playing in a window over every app; drag it anywhere."))
    Picker("Floating player shape", selection: $preferences.floatingPlayer.layout) {
      Text("Pill").tag(NowPlayingFloatingLayout.pill)
      Text("Card").tag(NowPlayingFloatingLayout.card)
    }
    Toggle("Song in the menu bar", isOn: $preferences.menuBarPlayer.isOn)
      .help(Text("Click it for the player."))
    Picker("Menu bar player", selection: $preferences.menuBarPlayer.size) {
      Text("Compact: the Cover").tag(DockMenuBarPlayerSize.compact)
      Text("Full: the Cover and the Song").tag(DockMenuBarPlayerSize.full)
    }
    .disabled(!preferences.menuBarPlayer.isOn)
  }
}

/// Settings → Dock → Apple's Dock: where the hidden Dock waits, as DockFix's "Position
/// of Apple's Dock": with the bar, or at another edge, so its reveal and the windows
/// minimised into it stay away from the bar.
struct DockSystemDockEdgeRow: View {
  @Binding var preferences: DockSettings

  var body: some View {
    Picker("Its edge", selection: $preferences.systemDockEdge) {
      Text("Same as the Dock").tag(DockEdge?.none)
      Text("Left").tag(DockEdge?.some(.left))
      Text("Bottom").tag(DockEdge?.some(.bottom))
      Text("Right").tag(DockEdge?.some(.right))
    }
    .disabled(!preferences.hidesSystemDock)
  }
}
