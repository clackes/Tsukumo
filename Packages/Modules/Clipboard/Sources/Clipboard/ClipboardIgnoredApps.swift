// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Apps as the Clipboard shows them: the ignored ones (Passwords and Keychain Access
/// always, plus the ones the user adds, as NotchNook's "ignored apps") and the app each
/// copy came from.
@MainActor
enum ClipboardApps {
  /// Names and icons looked up once per app while Clipboard runs.
  private static var names: [String: String] = [:]
  private static var icons: [String: NSImage] = [:]

  /// The bundle identifier of an app chosen in the open panel.
  static func bundleID(of url: URL) -> String? {
    Bundle(url: url)?.bundleIdentifier
  }

  /// The list with `id` added once; the apps that are always ignored are not repeated.
  static func adding(_ id: String, to list: [String]) -> [String] {
    guard !list.contains(id), !ClipboardReader.privateApps.contains(id) else { return list }
    return list + [id]
  }

  /// The app's name as Finder shows it, or its identifier when it is not installed.
  static func name(of id: String) -> String {
    if let cached = names[id] { return cached }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
    let display = FileManager.default.displayName(atPath: url.path)
    let name = display.hasSuffix(".app") ? String(display.dropLast(4)) : display
    names[id] = name
    return name
  }

  static func icon(of id: String) -> NSImage? {
    if let cached = icons[id] { return cached }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
    let icon = NSWorkspace.shared.icon(forFile: url.path)
    icons[id] = icon
    return icon
  }
}

/// Settings → Clipboard → Ignored Apps.
struct ClipboardIgnoredAppsSection: View {
  let options: ClipboardOptions

  var body: some View {
    Section {
      ForEach(ClipboardReader.privateApps.sorted(), id: \.self) { id in
        row(id) { Text("Always").foregroundStyle(.secondary) }
      }
      ForEach(options.ignoredApps, id: \.self) { id in
        row(id) {
          Button {
            options.ignoredApps.removeAll { $0 == id }
          } label: {
            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
          }
          .buttonStyle(.borderless)
          .help(Text("Remove"))
          .accessibilityLabel(Text("Remove \(ClipboardApps.name(of: id))"))
        }
      }
      Button("Add App…", action: choose)
    } header: {
      Text("Ignored Apps")
    } footer: {
      Text("What you copy while one of these apps is in front is never kept.")
    }
  }

  private func row(_ id: String, @ViewBuilder trailing: () -> some View) -> some View {
    HStack(spacing: 8) {
      if let icon = ClipboardApps.icon(of: id) {
        Image(nsImage: icon).resizable().frame(width: 18, height: 18)
      } else {
        Image(systemName: "app.dashed").frame(width: 18, height: 18)
      }
      Text(verbatim: ClipboardApps.name(of: id))
      Spacer(minLength: 0)
      trailing()
    }
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.application]
    panel.allowsMultipleSelection = true
    panel.canChooseDirectories = false
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    panel.prompt = String(localized: "Ignore")
    guard panel.runModal() == .OK else { return }
    options.ignoredApps = panel.urls.compactMap(ClipboardApps.bundleID(of:)).reduce(options.ignoredApps) {
      ClipboardApps.adding($1, to: $0)
    }
  }
}
