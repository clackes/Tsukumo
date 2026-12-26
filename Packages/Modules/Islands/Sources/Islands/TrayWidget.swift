// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// NotchNook's File Tray in the edge islands: files dropped here wait, as bookmarks that
/// follow them if they move, to be dragged out again, opened or sent with AirDrop. The
/// files stay where they are; the tray keeps only where they are.
@MainActor
@Observable
final class TrayModel {
  private(set) var items: [ShelfItem] = []
  /// Files being converted, and the last conversion that failed (its file's name).
  private(set) var converting: Set<UUID> = []
  private(set) var failedName: String?
  @ObservationIgnored private let url: URL

  /// More than the notch's shelf: an edge island has room for a longer list.
  static let limit = 24

  init(url: URL = TrayModel.defaultURL) {
    self.url = url
    let saved = (try? Data(contentsOf: url)).flatMap { try? PropertyListDecoder().decode([Data].self, from: $0) }
    items = Shelf.items(from: saved ?? [])
  }

  static var defaultURL: URL {
    let base =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent("Tsukumo/Islands/tray.plist")
  }

  func add(_ urls: [URL]) {
    let new = Shelf.adding(urls, to: items, limit: Self.limit)
    guard new != items else { return }
    items = new
    save()
  }

  func remove(_ id: UUID) {
    items.removeAll { $0.id == id }
    save()
  }

  func clear() {
    items = []
    save()
  }

  /// The file converted next to its original in the tray; a failure is named in the
  /// footer until the next conversion.
  func convert(_ item: ShelfItem, to format: TrayFormat) {
    guard !converting.contains(item.id) else { return }
    converting.insert(item.id)
    failedName = nil
    Task {
      do {
        let result = try await TrayConverter.convert(item.url, to: format)
        add([result])
      } catch {
        failedName = item.url.lastPathComponent
      }
      converting.remove(item.id)
    }
  }

  /// Files moved to the Trash or deleted meanwhile leave the tray when it shows.
  func dropMissing() {
    let present = items.filter { FileManager.default.fileExists(atPath: $0.url.path) }
    guard present.count != items.count else { return }
    items = present
    save()
  }

  private func save() {
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let data = try? PropertyListEncoder().encode(Shelf.bookmarks(for: items)) else { return }
    try? data.write(to: url, options: .atomic)
  }
}

/// The Tray widget (2×2 and 2×1): the files as icons with their names, each dragged out
/// as the file itself, opened with a click, or sent, shown in the Finder and removed
/// from its menu; AirDrop and Clear for all of them. No scrolling: what does not fit is
/// counted.
struct TrayWidget: View {
  let size: WidgetSize
  let model: TrayModel
  @State private var isTargeted = false
  @Environment(\.widgetCornerRadius) private var radius

  var body: some View {
    WidgetTile(symbol: "tray.and.arrow.down", title: title, tint: .teal) {
      content
    }
    .overlay {
      RoundedRectangle(cornerRadius: radius, style: .continuous)
        .strokeBorder(.teal, lineWidth: 2)
        .opacity(isTargeted ? 1 : 0)
    }
    .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
      for provider in providers {
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
          guard let url else { return }
          Task { @MainActor in model.add([url]) }
        }
      }
      return true
    }
    .onAppear { model.dropMissing() }
  }

  private var title: Text {
    model.items.isEmpty ? Text("Tray") : Text("Tray · \(model.items.count)")
  }

  /// Three to a row, so names can be read; two rows at 2×2, one at 2×1.
  private var capacity: Int { size.rows > 1 ? 6 : 3 }

  @ViewBuilder private var content: some View {
    if model.items.isEmpty {
      VStack(spacing: 4) {
        Image(systemName: "arrow.down.doc").font(.system(size: 16, weight: .semibold))
        Text("Drop files here").font(.system(size: 11))
      }
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
          .foregroundStyle(.secondary.opacity(0.6))
      }
    } else {
      VStack(alignment: .leading, spacing: 4) {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
          ForEach(model.items.suffix(capacity).reversed()) { item in
            TrayItemView(item: item, model: model)
          }
        }
        footer
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }

  private var footer: some View {
    HStack(spacing: 8) {
      if let failed = model.failedName {
        Text("Couldn't convert \(failed)").foregroundStyle(.red).lineLimit(1)
      } else if !model.converting.isEmpty {
        Text("Converting…")
      } else if model.items.count > capacity {
        Text("+\(model.items.count - capacity) more")
      }
      Spacer(minLength: 0)
      Button("AirDrop") { Shelf.airDrop(model.items.map(\.url)) }
      Button("Clear") { model.clear() }
    }
    .buttonStyle(.plain)
    .font(.system(size: 10, weight: .semibold))
    .foregroundStyle(.secondary)
  }
}

/// One file: its icon and name; newest first.
private struct TrayItemView: View {
  let item: ShelfItem
  let model: TrayModel

  var body: some View {
    Button {
      NSWorkspace.shared.open(item.url)
    } label: {
      VStack(spacing: 2) {
        Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
          .resizable()
          .frame(width: 28, height: 28)
        Text(verbatim: FileManager.default.displayName(atPath: item.url.path))
          .font(.system(size: 9))
          .lineLimit(1)
          .truncationMode(.middle)
      }
      .frame(maxWidth: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
    .contextMenu {
      Button("Open") { NSWorkspace.shared.open(item.url) }
      Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
      Button("AirDrop") { Shelf.airDrop([item.url]) }
      let formats = TrayConverter.formats(for: item.url)
      if !formats.isEmpty {
        Menu("Convert To") {
          ForEach(formats, id: \.self) { format in
            Button(format.title) { model.convert(item, to: format) }
          }
        }
      }
      Divider()
      Button("Remove from Tray") { model.remove(item.id) }
    }
    .help(Text(verbatim: FileManager.default.displayName(atPath: item.url.path)))
  }
}

extension IslandsModule {
  /// Tray: one list of files, shared by every Tray widget.
  func registerTrayWidget() {
    let tray = TrayModel()
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.tray", nameKey: "Tray", symbol: "tray.and.arrow.down", sizes: [.large, .wide],
        moduleID: context.moduleID),
      in: context.resources
    ) { TrayWidget(size: $0, model: tray) }
  }
}
