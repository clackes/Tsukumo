// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// The buttons of the Shortcuts widget, in their order.
enum Shortcut: String, CaseIterable, Identifiable, Sendable {
  case keepAwake, darkMode, lock, eject

  var id: String { rawValue }

  /// Dark mode needs the WindowServer's switch; Eject needs a disk to eject.
  func isEnabled(canSwitchAppearance: Bool, ejectableCount: Int) -> Bool {
    switch self {
    case .keepAwake, .lock: true
    case .darkMode: canSwitchAppearance
    case .eject: ejectableCount > 0
    }
  }

  func symbol(isOn: Bool) -> String {
    switch self {
    case .keepAwake: isOn ? "cup.and.heat.waves.fill" : "cup.and.saucer.fill"
    case .darkMode: "circle.lefthalf.filled"
    case .lock: "lock.fill"
    case .eject: "eject.fill"
    }
  }

  /// Under the button in the 2×1 widget.
  var shortTitle: LocalizedStringKey {
    switch self {
    case .keepAwake: "Awake"
    case .darkMode: "Dark"
    case .lock: "Lock"
    case .eject: "Eject"
    }
  }

  var title: LocalizedStringKey {
    switch self {
    case .keepAwake: "Keep the Mac awake"
    case .darkMode: "Dark mode"
    case .lock: "Lock screen"
    case .eject: "Eject disks"
    }
  }
}

/// What the Shortcuts widget shows besides Keep Awake: the appearance and the disks to
/// eject. It listens to their notifications only while one of its widgets is on screen
/// (in Tsukumo's Dock that is always); nothing is polled.
@MainActor
@Observable
final class ShortcutsModel {
  let keepAwake: KeepAwake
  private(set) var isDark = false
  private(set) var volumes: [URL] = []
  /// A disk was in use and stayed mounted at the last Eject.
  private(set) var ejectFailed = false
  @ObservationIgnored private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
  @ObservationIgnored private var viewers = 0

  init(keepAwake: KeepAwake) {
    self.keepAwake = keepAwake
  }

  func widgetAppeared() {
    viewers += 1
    guard viewers == 1 else { return }
    let changed: @Sendable (Notification) -> Void = { [weak self] _ in
      MainActor.assumeIsolated { self?.refresh() }
    }
    let workspace = NSWorkspace.shared.notificationCenter
    let distributed = DistributedNotificationCenter.default()
    let sources: [(NotificationCenter, Notification.Name)] = [
      (workspace, NSWorkspace.didMountNotification),
      (workspace, NSWorkspace.didUnmountNotification),
      (distributed, Notification.Name("AppleInterfaceThemeChangedNotification")),
    ]
    for (center, name) in sources {
      observers.append((center, center.addObserver(forName: name, object: nil, queue: .main, using: changed)))
    }
    refresh()
  }

  func widgetDisappeared() {
    viewers = max(0, viewers - 1)
    guard viewers == 0 else { return }
    stop()
  }

  /// The module stops: nothing is observed any more.
  func stop() {
    for observer in observers { observer.center.removeObserver(observer.token) }
    observers = []
    viewers = 0
  }

  func isOn(_ shortcut: Shortcut) -> Bool {
    switch shortcut {
    case .keepAwake: keepAwake.isOn
    case .darkMode: isDark
    case .lock, .eject: false
    }
  }

  func isEnabled(_ shortcut: Shortcut) -> Bool {
    shortcut.isEnabled(canSwitchAppearance: SystemActions.canSwitchAppearance, ejectableCount: volumes.count)
  }

  func run(_ shortcut: Shortcut) {
    switch shortcut {
    case .keepAwake:
      if keepAwake.isOn { keepAwake.stop() } else { keepAwake.start() }
    case .darkMode:
      let dark = !isDark
      SystemActions.setDarkMode(dark)
      isDark = dark
    case .lock:
      SystemActions.lockScreen()
    case .eject:
      let urls = volumes
      Task {
        ejectFailed = await SystemActions.eject(urls) > 0
        volumes = SystemActions.ejectableVolumes()
      }
    }
  }

  private func refresh() {
    isDark = SystemActions.isDarkMode
    volumes = SystemActions.ejectableVolumes()
  }
}

/// DockFix's Shortcuts widget: Keep Awake, Dark mode, Lock screen and Eject as small
/// round buttons, a square of four at 1×1 and a row with their names at 2×1, for the
/// islands, the strip and Tsukumo's Dock (DESIGN.md §2.7).
struct ShortcutsWidget: View {
  let size: WidgetSize
  let model: ShortcutsModel

  var body: some View {
    let cases = Shortcut.allCases
    Group {
      if size.columns > 1 {
        HStack(spacing: 0) {
          ForEach(cases) { shortcut in
            button(shortcut, diameter: 30, showsTitle: true).frame(maxWidth: .infinity)
          }
        }
      } else {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
          GridRow {
            button(cases[0], diameter: 25, showsTitle: false)
            button(cases[1], diameter: 25, showsTitle: false)
          }
          GridRow {
            button(cases[2], diameter: 25, showsTitle: false)
            button(cases[3], diameter: 25, showsTitle: false)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .modifier(WidgetSurface())
    .onAppear { model.widgetAppeared() }
    .onDisappear { model.widgetDisappeared() }
  }

  private func button(_ shortcut: Shortcut, diameter: CGFloat, showsTitle: Bool) -> some View {
    ShortcutButton(
      shortcut: shortcut, isOn: model.isOn(shortcut), diameter: diameter, showsTitle: showsTitle
    ) { model.run(shortcut) }
    .disabled(!model.isEnabled(shortcut))
    .help(Text(shortcut == .eject && model.ejectFailed ? "A disk is in use and stayed mounted." : shortcut.title))
  }
}

private struct ShortcutButton: View {
  let shortcut: Shortcut
  let isOn: Bool
  let diameter: CGFloat
  let showsTitle: Bool
  let action: () -> Void
  @Environment(\.widgetAccent) private var accent
  @Environment(\.isEnabled) private var isEnabled

  var body: some View {
    Button(action: action) {
      VStack(spacing: 3) {
        Image(systemName: shortcut.symbol(isOn: isOn))
          .font(.system(size: diameter * 0.42, weight: .semibold))
          .foregroundStyle(isOn ? Color.black : .white)
          .frame(width: diameter, height: diameter)
          .background(isOn ? (accent ?? .white) : .white.opacity(0.14), in: Circle())
        if showsTitle {
          Text(shortcut.shortTitle)
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
      .opacity(isEnabled ? 1 : 0.35)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(shortcut.title))
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}
