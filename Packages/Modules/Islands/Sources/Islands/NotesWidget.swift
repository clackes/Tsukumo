// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// Plain-text note kept in Application Support, saved shortly after typing stops.
@MainActor
@Observable
final class NotesModel {
  var text: String {
    didSet { scheduleSave() }
  }
  @ObservationIgnored private var save: Task<Void, Never>?
  @ObservationIgnored private let url: URL

  init(url: URL = NotesModel.defaultURL) {
    self.url = url
    text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
  }

  static var defaultURL: URL {
    let base =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent("Tsukumo/Islands/notes.txt")
  }

  /// Writes now; called on stop so nothing typed is lost.
  func flush() {
    save?.cancel()
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? text.write(to: url, atomically: true, encoding: .utf8)
  }

  private func scheduleSave() {
    save?.cancel()
    save = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(800))
      guard !Task.isCancelled else { return }
      self?.flush()
    }
  }
}

struct NotesWidget: View {
  @Bindable var model: NotesModel

  var body: some View {
    WidgetTile(symbol: "note.text", title: Text("Notes"), tint: .yellow) {
      TextEditor(text: $model.text)
        .font(.system(size: 12))
        .scrollContentBackground(.hidden)
        .scrollIndicators(.never)
        .overlay(alignment: .topLeading) {
          if model.text.isEmpty {
            Text("Write something…").font(.system(size: 12)).foregroundStyle(.tertiary).padding(.leading, 5)
              .allowsHitTesting(false)
          }
        }
    }
  }
}
