// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import SwiftUI

/// Panel of Tsukumo's menu bar icon, in the panel look (`Panel.swift`, from
/// Vorssaint's menu panel): the icon, a row of tabs, the tab's cards, then
/// Settings and Quit. The first tab lists the modules with their switches; each
/// running module with a panel adds its own tab, built only while shown.
struct StatusPopoverView: View {
  let model: AppModel
  let showsRestoreSwitcher: Bool
  let openSettings: () -> Void
  let restoreSwitcher: () -> Void
  /// Given to the module tabs as `closePanel`.
  let closePanel: () -> Void

  static let modulesTab = "tsukumo.modules"
  /// Chrome around the scrolling cards: header, tabs, footer, spacing.
  private static let chromeHeight: CGFloat = 150

  @AppStorage("panelTab") private var storedTab = StatusPopoverView.modulesTab
  @State private var contentHeight: CGFloat = 200

  var body: some View {
    let tabs = self.tabs
    let selected = tabs.contains { $0.id == storedTab } ? storedTab : Self.modulesTab
    VStack(alignment: .leading, spacing: PanelMetrics.padding) {
      header
      if tabs.count > 1 {
        PanelTabBar(tabs: tabs, selection: $storedTab)
      }
      ScrollView {
        content(for: selected)
          .frame(width: PanelMetrics.contentWidth, alignment: .leading)
          .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
      }
      .scrollBounceBehavior(.basedOnSize)
      .scrollIndicators(.automatic)
      .frame(height: min(contentHeight, maxContentHeight))
      if showsRestoreSwitcher {
        PanelRows {
          PanelButtonRow(symbol: "command", title: Text("Restore System ⌘⇥"), action: restoreSwitcher)
        }
      }
      HStack(spacing: TsukumoTokens.Spacing.sm) {
        PanelFooterButton(Text("Settings"), symbol: "gearshape", action: openSettings)
        PanelFooterButton(Text("Quit"), symbol: "power") { NSApp.terminate(nil) }
      }
    }
  }

  /// The panel never grows past the screen: taller content scrolls.
  private var maxContentHeight: CGFloat {
    max(160, (NSScreen.main?.visibleFrame.height ?? 760) - Self.chromeHeight - 40)
  }

  private var header: some View {
    Image(nsImage: NSApp.applicationIconImage)
      .resizable()
      .frame(width: 28, height: 28)
      .frame(maxWidth: .infinity)
      .accessibilityLabel(Text(verbatim: "Tsukumo"))
  }

  private var tabs: [PanelTab<String>] {
    var tabs = [PanelTab(id: Self.modulesTab, symbol: "square.grid.2x2", title: Text("Modules"))]
    for entry in model.registry.entries where model.registry.isRunning(entry.descriptor.id) {
      guard model.registry.module(entry.descriptor.id)?.panel != nil else { continue }
      tabs.append(
        PanelTab(
          id: entry.descriptor.id, symbol: entry.descriptor.symbol,
          title: Text(verbatim: model.name(of: entry.descriptor))))
    }
    return tabs
  }

  @ViewBuilder private func content(for tab: String) -> some View {
    if tab != Self.modulesTab, let module = model.registry.module(tab), let panel = module.panel {
      // Each panel titles its own cards.
      panel.id(tab).environment(\.closePanel, closePanel)
    } else {
      modulesList
    }
  }

  private var modulesList: some View {
    VStack(alignment: .leading, spacing: PanelMetrics.padding) {
      ForEach(ModuleGroup.sections(of: model.registry.entries), id: \.group) { section in
        let onCount = section.entries.count { model.registry.state(of: $0.descriptor.id) != .off }
        VStack(alignment: .leading, spacing: 6) {
          PanelSectionTitle(Text(LocalizedStringKey(section.group.titleKey))) {
            Text(verbatim: "\(onCount)/\(section.entries.count)").monospacedDigit()
          }
          .padding(.horizontal, 2)
          PanelRows {
            ForEach(section.entries, id: \.descriptor.id) { entry in
              ModuleRow(
                descriptor: entry.descriptor,
                name: model.name(of: entry.descriptor),
                state: model.registry.state(of: entry.descriptor.id)
              ) { enable in
                Task { await model.setEnabled(enable, id: entry.descriptor.id) }
              }
            }
          }
        }
      }
    }
  }
}

/// A module: its icon in the accent colour while on, its line, and the switch.
private struct ModuleRow: View {
  let descriptor: ModuleDescriptor
  let name: String
  let state: ModuleState
  let setEnabled: @Sendable (Bool) -> Void

  var body: some View {
    let isOn = state != .off
    PanelRow(
      symbol: descriptor.symbol,
      title: Text(verbatim: name),
      caption: caption,
      tint: isOn ? .accentColor : .secondary
    ) {
      Toggle(isOn: Binding(get: { isOn }, set: setEnabled)) { Text(verbatim: name) }
        .toggleStyle(.switch)
        .controlSize(.small)
        .labelsHidden()
        .disabled(state == .starting)
    }
  }

  private var caption: Text? {
    if case .suspended = state {
      return Text("Paused after a problem: see Settings.").foregroundStyle(.orange)
    }
    guard !descriptor.summaryKey.isEmpty else { return nil }
    return Text(LocalizedStringKey(descriptor.summaryKey))
  }
}
