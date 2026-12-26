// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import SwiftUI

@MainActor
struct IslandSettingsView: View {
  let model: IslandModel?
  let module: IslandModule

  var body: some View {
    Form {
      Section {
        Picker(
          "Open the island",
          selection: Binding(
            get: { model?.activation ?? .hover },
            set: { module.setActivation($0) }
          )
        ) {
          Text("On hover").tag(IslandActivation.hover)
          Text("On click").tag(IslandActivation.click)
        }
        .pickerStyle(.segmented)
        IslandAnimationSpeedRow(model: model, module: module)
        if model?.activation != .click {
          Toggle(
            "Don't open while typing",
            isOn: Binding(
              get: { model?.waitsForTyping ?? true },
              set: { module.setWaitsForTyping($0) }
            )
          )
          delaySlider(
            "Open after", range: IslandHoverDelays.open,
            value: Binding(get: { model?.openDelay ?? 0 }, set: { module.setOpenDelay($0) }))
          hapticToggle
        }
        delaySlider(
          "Close after the pointer leaves", range: IslandHoverDelays.close,
          value: Binding(get: { model?.closeDelay ?? 0 }, set: { module.setCloseDelay($0) }))
      } header: {
        Text("Opening")
      } footer: {
        Text(
          """
          The island closes when the pointer leaves. While you type, the pointer on the notch \
          opens it only once the keys have been still for a moment.
          """)
      }
      IslandLookSection(model: model, module: module)

      Section {
        Toggle(
          "Show when power is connected",
          isOn: Binding(
            get: { model?.showCharging ?? false },
            set: { module.setShowCharging($0) }
          )
        )
        Toggle(
          "Battery at 20% and 10%",
          isOn: Binding(get: { module.batteryWarning.isOn }, set: { module.batteryWarning.isOn = $0 }))
        Toggle(
          "Show on track change",
          isOn: Binding(
            get: { model?.showTrackChanges ?? false },
            set: { module.setShowTrackChanges($0) }
          )
        )
        if model?.showTrackChanges == true {
          Picker(
            "Track change",
            selection: Binding(get: { model?.trackChangePeeks ?? false }, set: { module.setTrackChangePeeks($0) })
          ) {
            Text("Beside the notch").tag(false)
            Text("Card with title and artist").tag(true)
          }
          .padding(.leading, 18)
        }
        idleRow
        Toggle(
          "Hide in full-screen apps",
          isOn: Binding(get: { model?.hidesInFullScreen ?? false }, set: { module.setHidesInFullScreen($0) }))
        Toggle(
          "Hide while the app playing is in front",
          isOn: Binding(get: { model?.hidesMusicInFront ?? false }, set: { module.setHidesMusicInFront($0) }))
        Toggle(
          "Swipe left or right on the closed island to change track",
          isOn: Binding(
            get: { model?.swipeChangesTrack ?? true },
            set: { module.setSwipeChangesTrack($0) }
          )
        )
        if model?.swipeChangesTrack ?? true {
          Toggle(
            "Swipe right for the next track",
            isOn: Binding(
              get: { model?.invertsTrackSwipe ?? false },
              set: { module.setInvertsTrackSwipe($0) }
            )
          )
        }
        Picker(
          "While playing",
          selection: Binding(
            get: { model?.playbackIndicator ?? .waveform },
            set: { module.setPlaybackIndicator($0) }
          )
        ) {
          Text("Waveform").tag(IslandPlaybackIndicator.waveform)
          Text("Colored bars").tag(IslandPlaybackIndicator.bars)
          Text("Still").tag(IslandPlaybackIndicator.still)
          Text("Picture").tag(IslandPlaybackIndicator.picture)
        }
        if model?.playbackIndicator == .picture {
          IslandPictureRow(module: module, hasPicture: model?.playbackPicture != nil)
        }
        Toggle(
          "Show artwork for Music tracks",
          isOn: Binding(
            get: { model?.artworkEnabled ?? false },
            set: { module.setArtworkEnabled($0) }
          )
        )
        if model?.artworkEnabled == true, model?.artworkDenied == true {
          LabeledContent {
            Button("Open System Settings") {
              if let url = PermissionBroker.settingsURL(for: .automation) { NSWorkspace.shared.open(url) }
            }
          } label: {
            Text("Permission to control Music is required.").foregroundStyle(.secondary)
          }
        }
        Toggle(
          "Show song lyrics in the island",
          isOn: Binding(
            get: { model?.lyricsEnabled ?? false },
            set: { module.setLyricsEnabled($0) }
          )
        )
      } header: {
        Text("Activities")
      } footer: {
        VStack(alignment: .leading, spacing: 4) {
          Text("The battery warning is the same switch as in Monitor.")
          Text("Tracks come from Music and Spotify. For artwork macOS asks for permission to control Music.")
          Text(
            """
            Lyrics come from lrclib.net: with lyrics on, in the island or on the lock screen, \
            the title, artist, album and duration of tracks are sent to that site.
            """)
        }
      }

      Section {
        Toggle(
          "Keep files in the island",
          isOn: Binding(
            get: { model?.shelfEnabled ?? false },
            set: { module.setShelfEnabled($0) }
          )
        )
        IslandShelfExtrasRows(model: model, module: module)
      } header: {
        Text("Files")
      } footer: {
        Text("Drag a file onto the notch to park it: from there you can drag it elsewhere or send it with AirDrop.")
      }

      Section {
        Toggle(
          "Show the next event",
          isOn: Binding(
            get: { model?.calendarEnabled ?? false },
            set: { module.setCalendarEnabled($0) }
          )
        )
        if model?.calendarEnabled == true {
          calendarOptions
        }
        if model?.calendarEnabled == true, model?.calendarAccess == .denied {
          LabeledContent {
            Button("Open System Settings") {
              if let url = PermissionBroker.settingsURL(for: .calendars) { NSWorkspace.shared.open(url) }
            }
          } label: {
            Text("Full calendar access is required.").foregroundStyle(.secondary)
          }
        }
      } header: {
        Text("Calendar")
      } footer: {
        Text(
          "Before an event the island announces it. With a Meet, Zoom or Teams link, Join appears."
        )
      }

      IslandSizeSection(model: model, module: module)
      systemSection
    }
    .formStyle(.grouped)
    .onAppear { module.refreshHUDPermissions() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      module.refreshHUDPermissions()
    }
    .navigationTitle(Text("Notch Island"))
    .disabled(model == nil)
  }

  // MARK: Lock screen and HUD

  private var systemSection: some View {
    Section {
      Toggle(
        "Show the lock when the screen is locked",
        isOn: Binding(get: { model?.lockEnabled ?? false }, set: { module.setLockEnabled($0) })
      )
      Toggle(
        "Show the island on the lock screen",
        isOn: Binding(get: { model?.lockScreenEnabled ?? false }, set: { module.setLockScreenEnabled($0) })
      )
      Toggle(
        "Show music on the lock screen",
        isOn: Binding(get: { model?.lockMediaEnabled ?? false }, set: { module.setLockMediaEnabled($0) })
      )
      Toggle(
        "Show lyrics next to the player",
        isOn: Binding(get: { model?.lockLyricsEnabled ?? false }, set: { module.setLockLyricsEnabled($0) })
      )
      .padding(.leading, 18)
      .disabled(model?.lockMediaEnabled != true)
      Toggle(
        isOn: Binding(get: { model?.lockBackdropEnabled ?? false }, set: { module.setLockBackdropEnabled($0) })
      ) {
        Text("Use artwork as background")
        Text(
          """
          Covers the clock, profile picture and password field. \
          Clicking the background shows them; Touch ID always works.
          """
        )
      }
      .padding(.leading, 18)
      .disabled(model?.lockMediaEnabled != true)
      Toggle(
        "Replace the volume and brightness HUDs",
        isOn: Binding(get: { model?.hudEnabled ?? false }, set: { module.setHUDEnabled($0) })
      )
      .disabled(model?.hudAccessibility != true && model?.hudEnabled != true)
      if model?.hudEnabled == true {
        Picker("HUD style", selection: Binding(get: { model?.hudStyle ?? .row }, set: { module.setHUDStyle($0) })) {
          Text("Under the notch").tag(IslandHUDStyle.row)
          Text("In the notch line").tag(IslandHUDStyle.inline)
        }
        .padding(.leading, 18)
      }
      permissionRow(
        "Accessibility", detail: "Required for the HUD", granted: model?.hudAccessibility == true,
        permission: .accessibility
      ) { module.requestHUDAccessibility() }
      permissionRow(
        "Input Monitoring", detail: "Only if macOS asks for it", granted: model?.hudInputMonitoring == true,
        permission: .inputMonitoring
      ) { module.requestHUDInputMonitoring() }
      if model?.hudEnabled == true, model?.hudTapFailed == true {
        LabeledContent {
          Button("Restart Tsukumo") { try? LocalAppRelauncher.restart() }
        } label: {
          Text("macOS has not enabled key interception yet: grant the permissions above and restart.")
            .foregroundStyle(.orange)
        }
      }
    } header: {
      Text("System")
    } footer: {
      VStack(alignment: .leading, spacing: 4) {
        Text("With the HUD on, Tsukumo handles the volume and brightness keys and the bar appears under the notch.")
        Text("The lock screen and brightness use private macOS functions: they may stop working.")
      }
    }
  }
}

extension IslandSettingsView {
  private func permissionRow(
    _ title: LocalizedStringKey, detail: LocalizedStringKey, granted: Bool, permission: Permission,
    request: @escaping () -> Void
  ) -> some View {
    LabeledContent {
      if granted {
        Label("Granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
      } else {
        Button("Grant…") {
          request()
          if let url = PermissionBroker.settingsURL(for: permission) { NSWorkspace.shared.open(url) }
        }
      }
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
        Text(detail).font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  /// NotchNook's haptic feedback when the island opens on hover.
  private var hapticToggle: some View {
    Toggle(
      "Tap the trackpad when it opens",
      isOn: Binding(get: { model?.opensWithHaptic ?? false }, set: { module.setOpensWithHaptic($0) }))
  }

  /// How long paused music stays in the closed island (NotchNook's idle timeout).
  private var idleRow: some View {
    LabeledContent {
      HStack {
        Slider(
          value: Binding(get: { model?.idleTimeout ?? 10 }, set: { module.setIdleTimeout($0) }),
          in: IslandHoverDelays.idle, step: 1
        )
        .frame(minWidth: 140)
        Group {
          if (model?.idleTimeout ?? 10) == 0 {
            Text("Hide at once")
          } else {
            Text(verbatim: "\(Int(model?.idleTimeout ?? 10)) s")
          }
        }
        .monospacedDigit()
        .frame(minWidth: 80, alignment: .trailing)
      }
    } label: {
      Text("Keep paused music in the closed island")
    }
  }

  /// When to announce an event, and only meetings with a call link.
  @ViewBuilder private var calendarOptions: some View {
    Picker(
      "Announce an event",
      selection: Binding(get: { model?.eventLeadMinutes ?? 5 }, set: { module.setEventLeadMinutes($0) })
    ) {
      ForEach(CalendarLogic.leadMinutes, id: \.self) { minutes in
        Text("\(minutes) minutes before").tag(minutes)
      }
    }
    Toggle(
      "Only meetings with a call link",
      isOn: Binding(get: { model?.eventsNeedLink ?? false }, set: { module.setEventsNeedLink($0) }))

  }

  /// A delay in seconds, "Immediately" at zero.
  private func delaySlider(_ title: LocalizedStringKey, range: ClosedRange<Double>, value: Binding<Double>) -> some View
  {
    LabeledContent {
      HStack {
        Slider(value: value, in: range, step: 0.05).frame(minWidth: 140)
        Group {
          if value.wrappedValue == 0 {
            Text("Immediately")
          } else {
            Text(verbatim: String(format: "%.2f s", value.wrappedValue))
          }
        }
        .monospacedDigit()
        .frame(minWidth: 80, alignment: .trailing)
      }
    } label: {
      Text(title)
    }
  }
}
