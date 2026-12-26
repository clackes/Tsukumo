// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import Foundation
import ModuleKit
import Observation
import SwiftUI

/// `Progress` is thread-safe; the box only carries it to the main actor.
private struct ProgressBox: @unchecked Sendable {
  let progress: Progress
}

/// Downloads in progress, as browsers publish them for the Finder (the bar under a
/// file's icon). No polling and no reading of the folder: the subscription to
/// `~/Downloads` exists only while a Downloads widget is on screen, and macOS hands
/// over the downloads already running when it starts.
@MainActor
@Observable
final class DownloadsModel {
  struct Item: Identifiable, Equatable {
    let id: UUID
    var url: URL
    /// 0…1, or nil while the size is unknown.
    var fraction: Double?
    var isFinished = false

    /// Name without the browser's temporary extension.
    var name: String { DownloadsModel.finalURL(url).lastPathComponent }
  }

  private(set) var items: [Item] = []
  @ObservationIgnored private var subscriber: Any?
  @ObservationIgnored private var observations: [UUID: NSKeyValueObservation] = [:]
  @ObservationIgnored private var ids: [ObjectIdentifier: UUID] = [:]
  @ObservationIgnored private var viewers = 0
  /// Finished downloads kept in the list.
  static let finishedLimit = 3

  static var folder: URL {
    FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
      ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
  }

  /// Safari writes into `name.download`, Chrome into `name.crdownload`, Firefox into `name.part`.
  nonisolated static func finalURL(_ url: URL) -> URL {
    ["download", "crdownload", "part"].contains(url.pathExtension.lowercased()) ? url.deletingPathExtension() : url
  }

  func viewerAppeared() {
    viewers += 1
    if viewers == 1 { subscribe() }
  }

  func viewerDisappeared() {
    viewers = max(0, viewers - 1)
    if viewers == 0 { unsubscribe() }
  }

  /// Called by the module when it stops.
  func reset() {
    viewers = 0
    unsubscribe()
    items.removeAll()
  }

  private func subscribe() {
    guard subscriber == nil else { return }
    subscriber = Progress.addSubscriber(forFileURL: Self.folder) { [weak self] progress in
      let box = ProgressBox(progress: progress)
      Task { @MainActor in self?.began(box.progress) }
      return { Task { @MainActor in self?.ended(box.progress) } }
    }
  }

  private func unsubscribe() {
    if let subscriber { Progress.removeSubscriber(subscriber) }
    subscriber = nil
    observations.removeAll()
    ids.removeAll()
    // Running downloads come back with the next subscription; finished ones stay.
    items.removeAll { !$0.isFinished }
  }

  func began(_ progress: Progress) {
    guard let url = progress.fileURL ?? progress.userInfo[.fileURLKey] as? URL,
      ids[ObjectIdentifier(progress)] == nil
    else { return }
    let id = UUID()
    ids[ObjectIdentifier(progress)] = id
    items.removeAll { $0.isFinished && $0.url == Self.finalURL(url) }
    items.insert(Item(id: id, url: url, fraction: Self.fraction(of: progress)), at: 0)
    let box = ProgressBox(progress: progress)
    observations[id] = progress.observe(\.fractionCompleted) { [weak self] _, _ in
      Task { @MainActor in self?.update(id, fraction: Self.fraction(of: box.progress)) }
    }
  }

  func ended(_ progress: Progress) {
    guard let id = ids.removeValue(forKey: ObjectIdentifier(progress)) else { return }
    observations[id] = nil
    guard let index = items.firstIndex(where: { $0.id == id }) else { return }
    // A cancelled download leaves the list; a finished one stays, with its final name.
    if progress.isCancelled || progress.fractionCompleted < 0.999 {
      items.remove(at: index)
      return
    }
    var item = items.remove(at: index)
    item.url = Self.finalURL(item.url)
    item.fraction = 1
    item.isFinished = true
    let firstFinished = items.firstIndex(where: \.isFinished) ?? items.endIndex
    items.insert(item, at: firstFinished)
    let finished = items.indices.filter { items[$0].isFinished }
    if finished.count > Self.finishedLimit { items.remove(at: finished[Self.finishedLimit]) }
  }

  /// One redraw per percent, not one per packet.
  private func update(_ id: UUID, fraction: Double?) {
    guard let index = items.firstIndex(where: { $0.id == id }) else { return }
    let old = items[index].fraction.map { Int($0 * 100) }
    let new = fraction.map { Int($0 * 100) }
    if old != new { items[index].fraction = fraction }
  }

  private nonisolated static func fraction(of progress: Progress) -> Double? {
    progress.isIndeterminate ? nil : min(max(progress.fractionCompleted, 0), 1)
  }
}

struct DownloadsWidget: View {
  let size: WidgetSize
  let model: DownloadsModel

  var body: some View {
    WidgetTile(symbol: "arrow.down.circle", title: Text("Downloads"), tint: .blue) {
      if model.items.isEmpty {
        empty
      } else {
        VStack(alignment: .leading, spacing: size.rows > 1 ? 8 : 4) {
          ForEach(model.items.prefix(size.rows > 1 ? 3 : 1)) { DownloadRow(item: $0) }
        }
      }
    }
    .onAppear { model.viewerAppeared() }
    .onDisappear { model.viewerDisappeared() }
  }

  private var empty: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("No downloads").font(.caption).foregroundStyle(.secondary)
      if size.columns > 1 {
        Button("Open the folder") { NSWorkspace.shared.open(DownloadsModel.folder) }
          .buttonStyle(.plain)
          .font(.caption2.weight(.semibold))
          .foregroundStyle(.blue)
      }
    }
  }
}

private struct DownloadRow: View {
  let item: DownloadsModel.Item

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 4) {
        Text(verbatim: item.name).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 0)
        if item.isFinished {
          Button {
            NSWorkspace.shared.activateFileViewerSelecting([item.url])
          } label: {
            Image(systemName: "magnifyingglass").font(.caption2.weight(.semibold))
          }
          .buttonStyle(.plain)
          .help(Text("Show in Finder"))
          .accessibilityLabel(Text("Show in Finder"))
        } else if let fraction = item.fraction {
          Text(verbatim: "\(Int(fraction * 100))%").font(.caption2).monospacedDigit().foregroundStyle(.secondary)
        }
      }
      if !item.isFinished {
        SegmentedMeter(fraction: item.fraction ?? 0, tint: .blue, segments: 18)
          .opacity(item.fraction == nil ? 0.4 : 1)
      }
    }
    .accessibilityElement(children: .combine)
    // A finished file can be dragged out, to Mail or another folder.
    .onDrag { item.isFinished ? NSItemProvider(contentsOf: item.url) ?? NSItemProvider() : NSItemProvider() }
  }
}
