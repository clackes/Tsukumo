// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import SwiftUI
import UniformTypeIdentifiers

/// The islands' layouts in one file, to keep or to take to another Mac (DESIGN.md
/// §2.1.2, "export/import"): the right and left islands' pages and the strip. Only
/// where the widgets are: their own data (notes, to-dos, the Tray) stays on the Mac.
struct IslandsLayoutFile: Codable, Equatable {
  static let currentVersion = 1

  var version = currentVersion
  var right: WidgetGrid?
  var left: WidgetGrid?
  var strip: WidgetGrid?

  /// A file of a version this one reads, keeping each layout that fits its board; nil
  /// when it is not such a file or nothing in it fits.
  static func read(_ data: Data) -> IslandsLayoutFile? {
    guard let file = try? JSONDecoder().decode(IslandsLayoutFile.self, from: data),
      file.version == currentVersion
    else { return nil }
    let edge = { (grid: WidgetGrid?) in
      grid.flatMap { $0.columns == IslandsLayout.columns && $0.rows == IslandsLayout.rows ? $0 : nil }
    }
    let strip = file.strip.flatMap {
      $0.columns == TopStripLayout.columns && $0.rows == TopStripLayout.rows && $0.pages.count == 1 ? $0 : nil
    }
    let checked = IslandsLayoutFile(right: edge(file.right), left: edge(file.left), strip: strip)
    return checked.right == nil && checked.left == nil && checked.strip == nil ? nil : checked
  }

  func encoded() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(self)
  }
}

extension IslandsModule {
  /// The layouts in use, each island's default where none was saved.
  func layoutFile() -> IslandsLayoutFile {
    let settings = context.settings
    let id = context.moduleID
    return IslandsLayoutFile(
      right: IslandsLayout.validated(settings.value(forKey: IslandsLayout.key(.right), moduleID: id), side: .right),
      left: IslandsLayout.validated(settings.value(forKey: IslandsLayout.key(.left), moduleID: id), side: .left),
      strip: TopStripLayout.validated(settings.value(forKey: TopStripLayout.key, moduleID: id)))
  }

  /// "Export Layout…": the layouts in a JSON file where the user says.
  func exportLayout() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = String(localized: "Islands Layout") + ".json"
    NSApp.activate()
    guard panel.runModal() == .OK, let url = panel.url, let data = try? layoutFile().encoded() else { return }
    try? data.write(to: url, options: .atomic)
  }

  /// "Import Layout…": the layouts in the file chosen replace those in use; a layout
  /// that does not fit its board is left as it is. False when the file is not one.
  @discardableResult
  func importLayout() -> Bool {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.allowsMultipleSelection = false
    panel.prompt = String(localized: "Replace Layout")
    NSApp.activate()
    guard panel.runModal() == .OK, let url = panel.url else { return true }
    guard let data = try? Data(contentsOf: url), let file = IslandsLayoutFile.read(data) else { return false }
    apply(file)
    return true
  }

  func apply(_ file: IslandsLayoutFile) {
    if let right = file.right { resetLayout(.right, to: right) }
    if let left = file.left { resetLayout(.left, to: left) }
    if let strip = file.strip { resetStrip(to: strip) }
  }
}

/// Settings → Islands: the layouts to and from a file.
struct IslandsLayoutFileSection: View {
  let module: IslandsModule
  @State private var failed = false

  var body: some View {
    Section {
      HStack {
        Button("Export Layout…") { module.exportLayout() }
        Spacer()
        Button("Import Layout…") { failed = !module.importLayout() }
      }
      if failed {
        Text("That file is not a layout of the islands.").font(.caption).foregroundStyle(.red)
      }
    } footer: {
      Text(
        """
        The right and left islands' pages and the strip, in a file to keep or to use on another \
        Mac. Importing replaces them; the widgets' own contents, such as notes, stay as they are.
        """)
    }
  }
}
