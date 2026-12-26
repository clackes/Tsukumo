// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import SwiftUI
import UniformTypeIdentifiers

/// The user's apps as icons (`FavoriteApps`), for the notch, the edge islands and the
/// strip: the dock's kept apps, wherever a board has room. Both island modules offer it,
/// so it is there with either one on.
public struct FavoriteAppsWidget: View {
  public nonisolated static let id = "apps.favorites"

  private let size: WidgetSize
  private let favorites: FavoriteApps
  @State private var isTargeted = false
  /// Names and icons, read when the widget appears and when the list changes.
  @State private var shown: [Entry] = []

  private struct Entry: Identifiable {
    let id: String
    let url: URL
    let name: String
    let icon: NSImage
  }

  @MainActor
  public static func register(in context: ModuleContext) {
    let favorites = context.settings.shared(FavoriteApps.self)
    context.widgets.register(
      WidgetDescriptor(
        id: id, nameKey: "Apps", symbol: "square.grid.2x2",
        sizes: [.wide, .large, .small, WidgetSize(columns: 4, rows: 1), .extraWide], moduleID: context.moduleID),
      in: context.resources
    ) { FavoriteAppsWidget(size: $0, favorites: favorites) }
  }

  private var iconSize: CGFloat { size == .small ? 24 : 30 }

  public var body: some View {
    ScrollView(.vertical) {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: iconSize), spacing: 6)], spacing: 6) {
        ForEach(shown) { app in button(app) }
      }
    }
    .scrollIndicators(.never)
    .overlay {
      if favorites.apps.isEmpty {
        Text("Drop apps here").font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
      }
    }
    .modifier(WidgetSurface())
    .overlay {
      RoundedRectangle(cornerRadius: WidgetMetrics.radius, style: .continuous)
        .strokeBorder(.blue, lineWidth: 2)
        .opacity(isTargeted ? 1 : 0)
    }
    .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
      for provider in providers {
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
          guard let app = url.flatMap({ FavoriteApps.bundleID(ofAppAt: $0.path) }) else { return }
          Task { @MainActor in favorites.add([app]) }
        }
      }
      return true
    }
    .onChange(of: favorites.apps, initial: true) { shown = favorites.apps.compactMap(Self.entry) }
  }

  private func button(_ app: Entry) -> some View {
    Button {
      NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
    } label: {
      Image(nsImage: app.icon).resizable().frame(width: iconSize, height: iconSize).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(Text(verbatim: app.name))
    .accessibilityLabel(Text(verbatim: app.name))
    .rightClickMenu {
      [
        ActionMenuItem(String(localized: "Remove from Apps")) { favorites.remove(app.id) },
        ActionMenuItem(String(localized: "Show in Finder")) {
          NSWorkspace.shared.activateFileViewerSelecting([app.url])
        },
      ]
    }
    .accessibilityAction(named: Text("Remove from Apps")) { favorites.remove(app.id) }
  }

  private static func entry(_ bundleID: String) -> Entry? {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
    return Entry(
      id: bundleID, url: url, name: AppNames.name(ofAppAt: url), icon: NSWorkspace.shared.icon(forFile: url.path))
  }
}
