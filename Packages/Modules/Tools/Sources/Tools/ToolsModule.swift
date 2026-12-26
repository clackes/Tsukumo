// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import SwiftUI

/// Everyday tools from the Vorssaint inventory (DESIGN.md §2.7): Keep Awake, quick
/// toggles and quitting apps, in a tab of Tsukumo's panel. At rest nothing runs: the
/// resources are Keep Awake's power assertion and its one-shot end while it is on, the
/// launch, quit and power listeners only while an automatic rule is set, the
/// Accessibility observers of Quit on close only while its list is not empty, and the
/// appearance and disk notifications of the Shortcuts widget while one is on screen.
@MainActor
public final class ToolsModule: TsukumoModule {
  public nonisolated static let descriptor = ModuleDescriptor(
    id: "tools",
    nameKey: "Tools",
    summaryKey: "Keep awake, quick toggles and quitting apps.",
    guideKey: "The tools are in the Tools tab of Tsukumo's menu. This page has their options.",
    group: .system,
    symbol: "wrench.and.screwdriver",
    tint: .blue,
    energyClass: .zero
  )

  private let context: ModuleContext
  private var keepAwake: KeepAwake?
  private var autoAwake: AutoAwake?
  private var quitOnClose: QuitOnClose?
  private var dockClicks: DockClicks?
  private var quitGuard: QuitGuard?
  private var cleaning: CleaningMode?

  public init(context: ModuleContext) {
    self.context = context
  }

  public func start() async throws {
    let id = Self.descriptor.id
    let settings = context.settings
    let keepAwake = KeepAwake()
    keepAwake.length = settings.value(forKey: "keepAwakeLength", moduleID: id) ?? .hour
    keepAwake.keepsDisplayOn = settings.value(forKey: "keepsDisplayOn", moduleID: id) ?? true
    let autoAwake = AutoAwake(resources: context.resources)
    autoAwake.rules = settings.value(forKey: "autoAwake", moduleID: id) ?? AutoAwake.Rules()
    autoAwake.keepsDisplayOn = keepAwake.keepsDisplayOn
    autoAwake.onRulesChange = { try? settings.set($0, forKey: "autoAwake", moduleID: id) }
    keepAwake.onPreferencesChange = { [weak keepAwake, weak autoAwake] in
      guard let keepAwake else { return }
      autoAwake?.keepsDisplayOn = keepAwake.keepsDisplayOn
      try? settings.set(keepAwake.length, forKey: "keepAwakeLength", moduleID: id)
      try? settings.set(keepAwake.keepsDisplayOn, forKey: "keepsDisplayOn", moduleID: id)
    }
    // Turning the module off (or quitting) releases the assertions.
    context.resources.add(.other) {
      keepAwake.stop()
      autoAwake.stop()
    }
    autoAwake.start()
    self.keepAwake = keepAwake
    self.autoAwake = autoAwake
    registerShortcutsWidget(keepAwake: keepAwake)

    let quitGuard = QuitGuard(inputTaps: context.inputTaps, resources: context.resources)
    quitGuard.onChange = { try? settings.set($0, forKey: "quitProtection", moduleID: id) }
    if settings.value(forKey: "quitProtection", moduleID: id) ?? false { quitGuard.start() }
    self.quitGuard = quitGuard

    let quitOnClose = QuitOnClose(resources: context.resources)
    quitOnClose.apps = settings.value(forKey: "quitOnClose", moduleID: id) ?? []
    quitOnClose.onChange = { try? settings.set($0, forKey: "quitOnClose", moduleID: id) }
    quitOnClose.start()
    context.resources.add(.other) { quitOnClose.stop() }
    self.quitOnClose = quitOnClose

    let dockClicks = DockClicks(resources: context.resources)
    dockClicks.onChange = { try? settings.set($0, forKey: "dockClickHides", moduleID: id) }
    if settings.value(forKey: "dockClickHides", moduleID: id) ?? false { dockClicks.start() }
    self.dockClicks = dockClicks
    cleaning = CleaningMode(inputTaps: context.inputTaps, resources: context.resources)
  }

  public func stop() async {
    quitGuard?.stop()
    quitGuard = nil
    cleaning?.stop()
    cleaning = nil
    keepAwake = nil
    autoAwake = nil
    quitOnClose = nil
    dockClicks?.stop()
    dockClicks = nil
  }

  public var panel: AnyView? {
    guard let keepAwake, let autoAwake, let quitGuard, let cleaning else { return nil }
    return AnyView(
      ToolsPanelView(keepAwake: keepAwake, autoAwake: autoAwake, quitGuard: quitGuard, cleaning: cleaning))
  }

  public var settings: AnyView {
    AnyView(
      ToolsSettingsView(
        keepAwake: keepAwake, autoAwake: autoAwake, quitGuard: quitGuard, quitOnClose: quitOnClose,
        dockClicks: dockClicks))
  }

  /// DockFix's Shortcuts widget, for the islands, the strip and Tsukumo's Dock.
  private func registerShortcutsWidget(keepAwake: KeepAwake) {
    let model = ShortcutsModel(keepAwake: keepAwake)
    context.resources.add(.observer) { model.stop() }
    context.widgets.register(
      WidgetDescriptor(
        id: "tools.shortcuts", nameKey: "Shortcuts", symbol: "square.grid.2x2", sizes: [.small, .wide],
        moduleID: context.moduleID),
      in: context.resources
    ) { ShortcutsWidget(size: $0, model: model) }
  }

  /// Spaces go back to the order macOS had before Tsukumo fixed it.
  public static func restoreSystemState() {
    SpacesOrder.release()
  }
}

private struct ToolsSettingsView: View {
  let keepAwake: KeepAwake?
  let autoAwake: AutoAwake?
  let quitGuard: QuitGuard?
  let quitOnClose: QuitOnClose?
  let dockClicks: DockClicks?

  var body: some View {
    Form {
      if let keepAwake {
        Section {
          Picker("Keep awake for", selection: Binding(get: { keepAwake.length }, set: { keepAwake.length = $0 })) {
            ForEach(KeepAwake.Length.allCases, id: \.self) { Text($0.title).tag($0) }
          }
          Toggle(
            "Keep the display on",
            isOn: Binding(get: { keepAwake.keepsDisplayOn }, set: { keepAwake.keepsDisplayOn = $0 }))
        } header: {
          Text("Keep Awake")
        } footer: {
          Text(
            """
            Start it from the Tools tab in Tsukumo's menu. While it is on, the Mac does not go to sleep \
            by itself; closing the lid still puts it to sleep.
            """)
        }
      }
      if let autoAwake {
        AutoAwakeSection(autoAwake: autoAwake)
      }
      if let quitGuard {
        Section {
          Toggle(
            "Press ⌘Q twice to quit", isOn: Binding(get: { quitGuard.isOn }, set: { quitGuard.setOn($0) }))
          if quitGuard.status == .needsAccessibility {
            QuitGuardAccessibilityNote()
          }
        } header: {
          Text("Quit Protection")
        } footer: {
          Text(
            """
            The first ⌘Q in an app is held back and a hint asks for a second one within a moment; holding \
            ⌘Q also quits. The Finder and Tsukumo are left out. It needs Accessibility, and the keyboard \
            is watched only while this is on.
            """)
        }
      }
      if let quitOnClose {
        QuitOnCloseSection(quitOnClose: quitOnClose)
      }
      if let dockClicks {
        DockClicksSection(dockClicks: dockClicks)
      }
      Section {
        Text(
          """
          The Tools tab also switches between light and dark, locks the screen, turns the display off, \
          starts the screen saver, locks the keyboard for cleaning, ejects external disks, shows hidden \
          files and hides desktop icons in the Finder, keeps Spaces in a fixed order and quits apps. Only \
          the keyboard lock and Quit Protection need Accessibility. Fixed Spaces stay fixed while Tsukumo \
          is closed; turning Tools off or uninstalling Tsukumo puts back the order macOS had.
          """
        )
        .foregroundStyle(.secondary)
      }
    }
    .formStyle(.grouped)
    .navigationTitle(Text("Tools"))
    .disabled(keepAwake == nil)
  }
}

/// Shown when the keyboard tap could not be created.
struct QuitGuardAccessibilityNote: View {
  var body: some View {
    HStack {
      Text("Tsukumo needs Accessibility for this.").foregroundStyle(.orange)
      Spacer()
      Button("Open Settings") { NSWorkspace.shared.open(Self.accessibilitySettings) }
    }
    .font(.caption)
  }

  static let accessibilitySettings =
    URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")
}

extension KeepAwake.Length {
  var title: LocalizedStringKey {
    switch self {
    case .quarter: "15 minutes"
    case .hour: "1 hour"
    case .twoHours: "2 hours"
    case .indefinitely: "Until turned off"
    }
  }

  var shortTitle: LocalizedStringKey {
    switch self {
    case .quarter: "15m"
    case .hour: "1h"
    case .twoHours: "2h"
    case .indefinitely: "∞"
    }
  }
}
