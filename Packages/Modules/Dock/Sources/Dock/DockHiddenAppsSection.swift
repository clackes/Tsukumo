// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI

/// Settings → Dock → Hidden Apps (DockFix's): apps chosen with "Never Show in Dock",
/// each with a button that brings it back.
struct DockHiddenAppsSection: View {
  let module: DockModule
  let hidden: [String]

  var body: some View {
    Section {
      if hidden.isEmpty {
        Text("None")
          .foregroundStyle(.secondary)
      }
      ForEach(hidden, id: \.self) { bundleID in
        LabeledContent {
          Button("Show in Dock") { module.showInDock(bundleID) }
        } label: {
          HStack(spacing: TsukumoTokens.Spacing.sm) {
            Image(nsImage: Self.icon(of: bundleID))
              .resizable()
              .frame(width: 20, height: 20)
              .accessibilityHidden(true)
            Text(verbatim: module.installedName(of: bundleID) ?? bundleID)
          }
        }
      }
    } header: {
      Text("Hidden Apps")
    } footer: {
      Text(
        """
        "Never Show in Dock" in an app's menu puts it here: it gets no tile, even while it \
        runs. Nothing is quit. An app that was kept in the Dock leaves it.
        """)
    }
  }

  private static func icon(of bundleID: String) -> NSImage {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
      return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
    }
    return NSWorkspace.shared.icon(forFile: url.path)
  }
}
