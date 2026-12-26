// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import Foundation
import ModuleKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// `islands.folder` (DESIGN.md §2.1.6, from DockFix): the newest files of a folder the
/// user chose. The folder is read only while a Folder widget is on screen, off the main
/// thread, and again when it changes (a kqueue source on the folder, no polling).
@MainActor
@Observable
final class FolderModel {
  struct Item: Identifiable, Equatable, Sendable {
    let url: URL
    /// When it arrived in the folder (modification date if unknown).
    let date: Date
    var id: URL { url }
    var name: String { url.lastPathComponent }
  }

  private(set) var folder: URL?
  private(set) var items: [Item] = []
  /// The last copy into the folder failed.
  private(set) var copyFailed = false
  /// Saves the chosen folder (a bookmark, so it follows a rename) in the settings.
  @ObservationIgnored var onChoose: ((Data?) -> Void)?
  @ObservationIgnored private var viewers = 0
  @ObservationIgnored private var source: DispatchSourceFileSystemObject?
  @ObservationIgnored private var reloadTask: Task<Void, Never>?
  nonisolated static let limit = 5

  init(bookmark: Data?) {
    guard let bookmark else { return }
    var isStale = false
    folder = try? URL(resolvingBookmarkData: bookmark, options: .withoutUI, bookmarkDataIsStale: &isStale)
  }

  func choose(_ url: URL) {
    folder = url
    items = []
    copyFailed = false
    onChoose?(try? url.bookmarkData())
    guard viewers > 0 else { return }
    stopWatching()
    startWatching()
  }

  func viewerAppeared() {
    viewers += 1
    if viewers == 1 { startWatching() }
  }

  func viewerDisappeared() {
    viewers = max(0, viewers - 1)
    if viewers == 0 { stopWatching() }
  }

  /// Called by the module when it stops.
  func reset() {
    viewers = 0
    stopWatching()
  }

  /// Copies dropped files into the folder, next to what is there: never overwrites.
  func copyIn(_ urls: [URL]) {
    guard let folder, !urls.isEmpty else { return }
    Task { [weak self] in
      let copied = await Task.detached(priority: .userInitiated) { Self.copy(urls, into: folder) }.value
      self?.copyFailed = !copied
    }
  }

  private func startWatching() {
    guard let folder, source == nil else { return }
    reload(after: .zero)
    let descriptor = open(folder.path, O_EVTONLY)
    guard descriptor >= 0 else { return }
    let source = DispatchSource.makeFileSystemObjectSource(
      fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: .main)
    source.setEventHandler { [weak self] in
      MainActor.assumeIsolated { self?.reload(after: .milliseconds(200)) }
    }
    source.setCancelHandler { close(descriptor) }
    source.resume()
    self.source = source
  }

  private func stopWatching() {
    source?.cancel()
    source = nil
    reloadTask?.cancel()
    reloadTask = nil
  }

  /// A burst of changes (a copy, a download) becomes one read.
  private func reload(after delay: Duration) {
    guard let folder else { return }
    reloadTask?.cancel()
    reloadTask = Task { [weak self] in
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      let items = await Task.detached(priority: .utility) { Self.newest(in: folder, limit: Self.limit) }.value
      guard !Task.isCancelled, let self, self.folder == folder, self.items != items else { return }
      self.items = items
    }
  }

  nonisolated static func newest(in folder: URL, limit: Int) -> [Item] {
    let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey]
    let urls =
      (try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
    let items = urls.map { url in
      let values = try? url.resourceValues(forKeys: Set(keys))
      return Item(url: url, date: values?.addedToDirectoryDate ?? values?.contentModificationDate ?? .distantPast)
    }
    return newest(items, limit: limit)
  }

  /// Newest first; the same date sorts by name, as in the Finder.
  nonisolated static func newest(_ items: [Item], limit: Int) -> [Item] {
    let sorted = items.sorted {
      $0.date != $1.date ? $0.date > $1.date : $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
    return Array(sorted.prefix(limit))
  }

  nonisolated static func copy(_ urls: [URL], into folder: URL) -> Bool {
    let manager = FileManager.default
    var existing = Set((try? manager.contentsOfDirectory(atPath: folder.path)) ?? [])
    var copied = true
    // A file dropped back into its own folder stays where it is.
    for url in urls where url.deletingLastPathComponent().standardizedFileURL != folder.standardizedFileURL {
      let name = freeName(for: url.lastPathComponent, existing: existing)
      do {
        try manager.copyItem(at: url, to: folder.appendingPathComponent(name))
        existing.insert(name)
      } catch {
        copied = false
      }
    }
    return copied
  }

  /// "Report.pdf" becomes "Report 2.pdf" if the name is taken, as in the Finder.
  /// Case-insensitive, like the Mac's disks.
  nonisolated static func freeName(for name: String, existing: Set<String>) -> String {
    let taken = Set(existing.map { $0.lowercased() })
    guard taken.contains(name.lowercased()) else { return name }
    let base = (name as NSString).deletingPathExtension
    let ext = (name as NSString).pathExtension
    var number = 2
    while true {
      let candidate = ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
      if !taken.contains(candidate.lowercased()) { return candidate }
      number += 1
    }
  }
}

enum FolderPicker {
  @MainActor
  static func choose(for model: FolderModel) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = String(localized: "Choose")
    panel.message = String(localized: "The Folder widget shows the newest files of this folder.")
    NSApp.activate()
    guard panel.runModal() == .OK, let url = panel.url else { return }
    model.choose(url)
  }
}

struct FolderWidget: View {
  let size: WidgetSize
  let model: FolderModel
  @State private var isTargeted = false
  @Environment(\.widgetCornerRadius) private var radius

  var body: some View {
    WidgetTile(symbol: "folder.fill", title: title, tint: .blue) {
      if model.folder == nil {
        Button("Choose a Folder…") { FolderPicker.choose(for: model) }
          .buttonStyle(.plain)
          .font(.caption.weight(.semibold))
          .foregroundStyle(.blue)
      } else if model.items.isEmpty {
        Text("Empty folder").font(.caption).foregroundStyle(.secondary)
      } else {
        VStack(alignment: .leading, spacing: 3) {
          ForEach(model.items.prefix(size.rows > 1 ? FolderModel.limit : 2)) { FolderRow(item: $0) }
          if model.copyFailed, size.rows > 1 {
            Text("Some files couldn't be copied.").font(.caption2).foregroundStyle(.red)
          }
        }
      }
    }
    .overlay {
      RoundedRectangle(cornerRadius: radius, style: .continuous)
        .strokeBorder(.blue, lineWidth: 2)
        .opacity(isTargeted ? 1 : 0)
    }
    // Files dropped here are copied into the folder.
    .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
      guard model.folder != nil else { return false }
      for provider in providers {
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
          guard let url else { return }
          Task { @MainActor in model.copyIn([url]) }
        }
      }
      return true
    }
    .onAppear { model.viewerAppeared() }
    .onDisappear { model.viewerDisappeared() }
  }

  private var title: Text {
    guard let folder = model.folder else { return Text("Folder") }
    return Text(verbatim: FileManager.default.displayName(atPath: folder.path))
  }
}

private struct FolderRow: View {
  let item: FolderModel.Item

  var body: some View {
    Button {
      NSWorkspace.shared.open(item.url)
    } label: {
      HStack(spacing: 5) {
        Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
          .resizable()
          .frame(width: 14, height: 14)
        Text(verbatim: item.name).font(.caption).lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 0)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(Text(verbatim: item.name))
    // Drag a file out, to Mail or another folder.
    .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
  }
}
