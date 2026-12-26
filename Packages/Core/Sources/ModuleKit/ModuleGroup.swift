// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

/// Where a module is listed in Settings and in the panel: modules that work on the same
/// part of the Mac stay together, in this order.
public enum ModuleGroup: String, Sendable, CaseIterable, Identifiable {
  case islands, dock, windows, typing, system

  public var id: String { rawValue }

  /// Key in the String Catalog; the UI resolves it.
  public var titleKey: String {
    switch self {
    case .islands: "Islands"
    case .dock: "Dock & Menu Bar"
    case .windows: "Windows & Apps"
    case .typing: "Typing & Clipboard"
    case .system: "System & Files"
    }
  }

  /// The groups that have entries, each with its own in the order they were registered.
  public static func sections(of entries: [ModuleEntry]) -> [(group: ModuleGroup, entries: [ModuleEntry])] {
    allCases.compactMap { group in
      let own = entries.filter { $0.descriptor.group == group }
      return own.isEmpty ? nil : (group, own)
    }
  }
}
