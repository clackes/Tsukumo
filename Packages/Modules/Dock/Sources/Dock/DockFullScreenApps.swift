// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// DockFix's full-screen app rules: per app, how the dock stands over its full screen,
/// in place of the general choice.
extension DockSettings {
  /// The choice for the full-screen app in front: its own rule, or the general one.
  func fullScreenPresence(for bundleID: String?) -> DockFullScreen {
    bundleID.flatMap { fullScreenRules[$0] } ?? fullScreen
  }

  /// The bar may join full-screen desktops: some choice shows it there.
  var joinsFullScreen: Bool {
    fullScreen != .never || fullScreenRules.values.contains { $0 != .never }
  }

  /// Full screen needs reading: a choice depends on it ("At the Edge", or any rule).
  var checksFullScreen: Bool {
    fullScreen == .atEdge || !fullScreenRules.isEmpty
  }

  /// DockFix's presences: hidden, onReveal, visible.
  static let dockFixPresences: [String: DockFullScreen] = ["hidden": .never, "onReveal": .atEdge, "visible": .always]
}

/// Settings → Dock → Full-Screen Apps: the apps with a rule of their own.
struct DockFullScreenAppsSection: View {
  let module: DockModule
  @Binding var preferences: DockSettings

  var body: some View {
    Section {
      ForEach(preferences.fullScreenRules.keys.sorted(by: sortsBefore), id: \.self) { bundleID in
        row(bundleID)
      }
      HStack {
        Spacer()
        Button("Add App…", action: addApps)
      }
    } header: {
      Text("Full-Screen Apps")
    } footer: {
      Text(
        """
        In these apps' full screen the Dock does as chosen here, in place of "In full-screen apps" \
        above. "Never" keeps it away even with the pointer at the edge.
        """)
    }
  }

  private func row(_ bundleID: String) -> some View {
    HStack(spacing: TsukumoTokens.Spacing.sm) {
      Image(nsImage: Self.icon(of: bundleID))
        .resizable()
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
      Picker(
        selection: Binding(
          get: { preferences.fullScreenRules[bundleID] ?? preferences.fullScreen },
          set: { preferences.fullScreenRules[bundleID] = $0 })
      ) {
        Text("Never").tag(DockFullScreen.never)
        Text("At the Edge").tag(DockFullScreen.atEdge)
        Text("Always").tag(DockFullScreen.always)
      } label: {
        Text(verbatim: module.installedName(of: bundleID) ?? bundleID)
      }
      Button {
        preferences.fullScreenRules[bundleID] = nil
      } label: {
        Image(systemName: "minus.circle")
          .accessibilityLabel(Text("Remove"))
      }
      .buttonStyle(.borderless)
      .help(Text("Remove"))
    }
  }

  private func sortsBefore(_ lhs: String, _ rhs: String) -> Bool {
    (module.installedName(of: lhs) ?? lhs).localizedStandardCompare(module.installedName(of: rhs) ?? rhs)
      == .orderedAscending
  }

  /// New rules start as "Never": the reason to add an app is most often to keep the
  /// Dock out of its full screen.
  private func addApps() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = true
    panel.allowedContentTypes = [.application]
    panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
    guard panel.runModal() == .OK else { return }
    for bundleID in panel.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier })
    where preferences.fullScreenRules[bundleID] == nil {
      preferences.fullScreenRules[bundleID] = .never
    }
  }

  private static func icon(of bundleID: String) -> NSImage {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
      return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
    }
    return NSWorkspace.shared.icon(forFile: url.path)
  }
}
