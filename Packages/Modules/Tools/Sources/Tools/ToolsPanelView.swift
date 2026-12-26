// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI

/// The Tools tab of Tsukumo's panel: Keep Awake, quick toggles, Quit apps.
/// States are read when the tab appears; nothing is observed while it is closed.
struct ToolsPanelView: View {
  let keepAwake: KeepAwake
  let autoAwake: AutoAwake
  let quitGuard: QuitGuard
  let cleaning: CleaningMode
  @State private var isDark = false
  @State private var showsHidden = false
  @State private var spacesFixed = false
  @State private var showsDesktop = true
  @State private var volumes: [URL] = []
  @State private var ejectFailed = false
  @State private var apps: [QuitCandidate] = []
  @State private var confirmsQuitAll = false

  var body: some View {
    VStack(alignment: .leading, spacing: PanelMetrics.padding) {
      keepAwakeSection
      togglesSection
      quitSection
    }
    .onAppear(perform: refresh)
    .onReceive(workspace(NSWorkspace.didLaunchApplicationNotification)) { _ in apps = QuitCandidate.running() }
    .onReceive(workspace(NSWorkspace.didTerminateApplicationNotification)) { _ in apps = QuitCandidate.running() }
    .onReceive(workspace(NSWorkspace.didMountNotification)) { _ in volumes = SystemActions.ejectableVolumes() }
    .onReceive(workspace(NSWorkspace.didUnmountNotification)) { _ in volumes = SystemActions.ejectableVolumes() }
  }

  /// Workspace notifications, observed only while the tab is on screen.
  private func workspace(_ name: Notification.Name) -> NotificationCenter.Publisher {
    NSWorkspace.shared.notificationCenter.publisher(for: name)
  }

  private func refresh() {
    isDark = SystemActions.isDarkMode
    showsHidden = SystemActions.showsHiddenFiles
    spacesFixed = SpacesOrder.isFixed
    showsDesktop = SystemActions.showsDesktopIcons
    volumes = SystemActions.ejectableVolumes()
    apps = QuitCandidate.running()
  }

  // MARK: Keep Awake

  private var keepAwakeSection: some View {
    VStack(alignment: .leading, spacing: 6) {
      PanelSectionTitle(Text("Keep Awake")).padding(.horizontal, 2)
      PanelRows {
        PanelToggleRow(
          symbol: keepAwake.isOn || autoAwake.reason != nil ? "cup.and.heat.waves.fill" : "cup.and.saucer",
          title: Text("Keep the Mac awake"),
          caption: keepAwakeCaption,
          isOn: Binding(get: { keepAwake.isOn }, set: { $0 ? keepAwake.start() : keepAwake.stop() }))
        PanelRow(symbol: "timer", title: Text("For")) {
          Picker(selection: Binding(get: { keepAwake.length }, set: { keepAwake.length = $0 })) {
            ForEach(KeepAwake.Length.allCases, id: \.self) { Text($0.shortTitle).tag($0) }
          } label: {
            Text("For")
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .frame(width: 150)
        }
        PanelToggleRow(
          symbol: "display", title: Text("Keep the display on"),
          isOn: Binding(get: { keepAwake.keepsDisplayOn }, set: { keepAwake.keepsDisplayOn = $0 }))
      }
    }
  }

  private var keepAwakeCaption: Text {
    guard keepAwake.isOn else {
      switch autoAwake.reason {
      case .app(let name): return Text("Awake while \(name) is open.")
      case .power: return Text("Awake while connected to power.")
      case nil: return Text("The Mac sleeps as usual.")
      }
    }
    guard let end = keepAwake.end else { return Text("Until you turn it off.") }
    return Text("Until \(end.formatted(date: .omitted, time: .shortened)).")
  }

  // MARK: Quick toggles

  private var togglesSection: some View {
    VStack(alignment: .leading, spacing: 6) {
      PanelSectionTitle(Text("Quick Toggles")).padding(.horizontal, 2)
      PanelRows {
        if SystemActions.canSwitchAppearance {
          PanelToggleRow(
            symbol: "circle.lefthalf.filled", title: Text("Dark mode"),
            isOn: Binding(
              get: { isDark },
              set: {
                SystemActions.setDarkMode($0)
                isDark = $0
              }))
        }
        PanelToggleRow(
          symbol: "eye", title: Text("Hidden files in the Finder"), caption: Text("The Finder restarts to apply it."),
          isOn: Binding(
            get: { showsHidden },
            set: {
              SystemActions.setShowsHiddenFiles($0)
              showsHidden = $0
            }))
        PanelToggleRow(
          symbol: "rectangle.split.3x1", title: Text("Keep Spaces in order"),
          caption: Text("macOS stops moving them by recent use. The Dock restarts."),
          isOn: Binding(
            get: { spacesFixed },
            set: {
              SpacesOrder.setFixed($0)
              spacesFixed = SpacesOrder.isFixed
            })
        )
        .disabled(!SpacesOrder.canChange)
        PanelToggleRow(
          symbol: "hand.raised", title: Text("Press ⌘Q twice to quit"), caption: quitCaption,
          isOn: Binding(get: { quitGuard.isOn }, set: { quitGuard.setOn($0) }))
        PanelButtonRow(symbol: "lock.fill", title: Text("Lock screen")) { SystemActions.lockScreen() }
        PanelButtonRow(symbol: "display", title: Text("Turn display off")) { SystemActions.turnDisplayOff() }
        PanelToggleRow(
          symbol: "menubar.dock.rectangle", title: Text("Desktop icons"),
          caption: Text("The Finder restarts to apply it."),
          isOn: Binding(
            get: { showsDesktop },
            set: {
              SystemActions.setShowsDesktopIcons($0)
              showsDesktop = $0
            }))
        PanelButtonRow(symbol: "sparkles.tv", title: Text("Start screen saver")) { SystemActions.startScreenSaver() }
        PanelButtonRow(
          symbol: "keyboard.badge.ellipsis", title: Text("Clean the keyboard"), caption: cleaningCaption,
          action: cleaning.start)
        PanelButtonRow(symbol: "eject.fill", title: Text("Eject disks"), caption: ejectCaption) {
          let urls = volumes
          Task {
            ejectFailed = await SystemActions.eject(urls) > 0
            volumes = SystemActions.ejectableVolumes()
          }
        }
        .disabled(volumes.isEmpty)
      }
    }
  }

  private var quitCaption: Text {
    switch quitGuard.status {
    case .needsAccessibility: Text("Tsukumo needs Accessibility for this.").foregroundStyle(.orange)
    case .on: Text("Or hold ⌘Q. The Finder is left out.")
    case .off: Text("A slip of ⌘Q no longer quits an app.")
    }
  }

  private var cleaningCaption: Text {
    cleaning.needsAccessibility
      ? Text("Tsukumo needs Accessibility for this.").foregroundStyle(.orange)
      : Text("Locks the keyboard for a minute; the mouse stays free.")
  }

  private var ejectCaption: Text {
    if ejectFailed { return Text("A disk is in use and stayed mounted.").foregroundStyle(.orange) }
    if volumes.isEmpty { return Text("No external disks.") }
    return Text("^[\(volumes.count) disk](inflect: true) to eject.")
  }

  // MARK: Quit apps

  private var quitSection: some View {
    VStack(alignment: .leading, spacing: 6) {
      PanelSectionTitle(Text("Quit Apps")) {
        Text(verbatim: "\(apps.count)").monospacedDigit()
      }
      .padding(.horizontal, 2)
      PanelRows {
        ForEach(apps) { app in
          QuitRow(app: app) { QuitCandidate.quit(app.pid) }
        }
        PanelButtonRow(
          symbol: "xmark.circle.fill",
          title: confirmsQuitAll ? Text("Click again to quit them all") : Text("Quit all apps"),
          tint: .red
        ) {
          guard confirmsQuitAll else {
            confirmsQuitAll = true
            return
          }
          confirmsQuitAll = false
          apps.forEach { QuitCandidate.quit($0.pid) }
        } trailing: {
          EmptyView()
        }
        .disabled(apps.isEmpty)
      }
    }
  }
}

private struct QuitRow: View {
  let app: QuitCandidate
  let quit: () -> Void
  @State private var hovering = false

  var body: some View {
    HStack(spacing: PanelMetrics.iconSpacing) {
      Image(nsImage: NSRunningApplication(processIdentifier: app.pid)?.icon ?? NSImage())
        .resizable()
        .frame(width: 20, height: 20)
        .frame(width: PanelMetrics.iconWidth)
      Text(verbatim: app.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
      Spacer(minLength: 0)
      Button(action: quit) {
        Image(systemName: "xmark")
          .font(.system(size: 10, weight: .bold))
          .frame(width: 20, height: 20)
          .background(Color.primary.opacity(hovering ? 0.14 : 0.07), in: Circle())
      }
      .buttonStyle(.plain)
      .onHover { hovering = $0 }
      .help(Text("Quit \(app.name)"))
      .accessibilityLabel(Text("Quit \(app.name)"))
    }
    .padding(.horizontal, PanelMetrics.rowHorizontalInset)
    .padding(.vertical, 6)
  }
}
