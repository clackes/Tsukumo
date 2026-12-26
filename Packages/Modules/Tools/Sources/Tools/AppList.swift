// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A list of apps chosen in Settings (Keep Awake automatically, Quit on close): one row
/// per app and an "Add App…" button that opens the Applications folder.
struct AppListRows: View {
  @Binding var bundleIDs: [String]

  var body: some View {
    ForEach(bundleIDs, id: \.self) { bundleID in
      AppListRow(bundleID: bundleID) { bundleIDs.removeAll { $0 == bundleID } }
    }
    Button("Add App…", action: choose)
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.application]
    panel.allowsMultipleSelection = true
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    panel.prompt = String(localized: "Add")
    guard panel.runModal() == .OK else { return }
    bundleIDs = AppListRows.adding(panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }, to: bundleIDs)
  }

  /// New identifiers go at the end, without duplicates or empty ones.
  static func adding(_ new: [String], to list: [String]) -> [String] {
    var result = list
    for id in new where !id.isEmpty && !result.contains(id) { result.append(id) }
    return result
  }
}

/// One app: icon and name if installed, otherwise its identifier.
private struct AppListRow: View {
  let bundleID: String
  let remove: () -> Void

  var body: some View {
    let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    HStack(spacing: 8) {
      if let url {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
          .resizable()
          .frame(width: 18, height: 18)
        Text(verbatim: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
      } else {
        Image(systemName: "app.dashed").frame(width: 18, height: 18)
        Text(verbatim: bundleID).foregroundStyle(.secondary)
      }
      Spacer()
      Button(action: remove) {
        Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(Text("Remove"))
    }
  }
}
