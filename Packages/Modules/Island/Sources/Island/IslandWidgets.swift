// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import MediaKit
import ModuleKit
import SwiftUI
import UniformTypeIdentifiers

/// Island's widgets for the edge islands (DESIGN.md §2.1.2): what plays, the
/// next event and the shelf with AirDrop. Same model and actions as the notch,
/// no sources of their own.
@MainActor
enum IslandWidgets {
  static func register(
    model: IslandModel, actions: IslandActions, context: ModuleContext,
    addToShelf: @escaping @MainActor ([URL]) -> Void
  ) {
    let id = context.moduleID
    FavoriteAppsWidget.register(in: context)
    context.widgets.register(
      WidgetDescriptor(
        id: "island.media", nameKey: "Now Playing", symbol: "music.note", sizes: [.wide, .small, .large], moduleID: id),
      in: context.resources
    ) { size in NowPlayingWidget(model: model, actions: actions, size: size) }
    context.widgets.register(
      WidgetDescriptor(
        id: "island.calendar", nameKey: "Up Next", symbol: "calendar", sizes: [.wide, .large], moduleID: id),
      in: context.resources
    ) { size in UpNextWidget(model: model, size: size) }
    context.widgets.register(
      WidgetDescriptor(
        id: "island.shelf", nameKey: "Shelf & AirDrop", symbol: "tray.and.arrow.down", sizes: [.large, .wide],
        moduleID: id),
      in: context.resources
    ) { size in ShelfWidget(model: model, actions: actions, size: size, addToShelf: addToShelf) }
  }
}

private struct ShelfWidget: View {
  let model: IslandModel
  let actions: IslandActions
  let size: WidgetSize
  let addToShelf: @MainActor ([URL]) -> Void
  @State private var isTargeted = false
  @State private var airDropTargeted = false

  var body: some View {
    WidgetTile(symbol: "tray.and.arrow.down", title: Text("Shelf"), tint: .cyan) {
      HStack(spacing: 6) {
        files
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
              .strokeBorder(isTargeted ? .cyan : .white.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
          )
          .dropDestination(for: URL.self) { urls, _ in
            addToShelf(urls.filter(\.isFileURL))
            return true
          } isTargeted: {
            isTargeted = $0
          }
        airDrop
      }
    }
  }

  @ViewBuilder private var files: some View {
    if model.shelf.isEmpty {
      Text("Drop files here").font(.caption2).foregroundStyle(.secondary)
    } else {
      ScrollView(.horizontal) {
        HStack(spacing: 6) {
          ForEach(model.shelf) { item in
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
              .resizable()
              .frame(width: 30, height: 30)
              .help(item.url.lastPathComponent)
              .draggable(item.url)
              .contextMenu {
                Button("Remove from Shelf") { actions.removeFromShelf(item.id) }
              }
          }
        }
        .padding(6)
      }
      .scrollIndicators(.never)
    }
  }

  /// Drop on it to send with AirDrop; click to send the whole shelf.
  private var airDrop: some View {
    Button(action: actions.airDropAll) {
      VStack(spacing: 2) {
        Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 16, weight: .semibold))
        if size.rows > 1 { Text("AirDrop").font(.caption2) }
      }
      .frame(width: 44)
      .frame(maxHeight: .infinity)
      .background(
        (airDropTargeted ? Color.blue : .white.opacity(0.1)),
        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
    .buttonStyle(.plain)
    .disabled(model.shelf.isEmpty)
    .dropDestination(for: URL.self) { urls, _ in
      Shelf.airDrop(urls.filter(\.isFileURL))
    } isTargeted: {
      airDropTargeted = $0
    }
    .accessibilityLabel(Text("AirDrop"))
  }
}
