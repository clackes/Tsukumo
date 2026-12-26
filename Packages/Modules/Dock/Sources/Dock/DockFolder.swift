// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI

/// How a folder in the dock lists its files.
enum DockFolderSort: String, Codable, CaseIterable, Sendable {
  case name, dateAdded, dateModified, kind

  var title: String {
    switch self {
    case .name: "Name"
    case .dateAdded: "Date Added"
    case .dateModified: "Date Modified"
    case .kind: "Kind"
    }
  }
}

struct DockFolderEntry: Identifiable, Equatable {
  let url: URL
  let name: String
  var id: String { url.path }
}

/// A folder's files, read when its grid opens and never watched (DESIGN.md §2.2.3,
/// phase 3: no work while closed).
enum DockFolderContents {
  /// The grid shows this many at most; "Open in Finder" has the rest.
  static let limit = 60

  /// The visible files, sorted, or nil when the folder cannot be read: it is gone, or
  /// the user did not let Tsukumo into a protected folder such as Downloads.
  static func entries(of folder: URL, sort: DockFolderSort) -> [DockFolderEntry]? {
    let keys: Set<URLResourceKey> = [
      .localizedNameKey, .addedToDirectoryDateKey, .contentModificationDateKey, .contentTypeKey,
    ]
    guard
      let urls = try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
    else { return nil }
    let files = urls.map { url -> (url: URL, values: URLResourceValues?) in
      (url, try? url.resourceValues(forKeys: keys))
    }
    let name = { (file: (url: URL, values: URLResourceValues?)) in
      file.values?.localizedName ?? file.url.lastPathComponent
    }
    let sorted = files.sorted { lhs, rhs in
      switch sort {
      case .name:
        return name(lhs).localizedStandardCompare(name(rhs)) == .orderedAscending
      case .dateAdded:
        return (lhs.values?.addedToDirectoryDate ?? .distantPast) > (rhs.values?.addedToDirectoryDate ?? .distantPast)
      case .dateModified:
        return (lhs.values?.contentModificationDate ?? .distantPast)
          > (rhs.values?.contentModificationDate ?? .distantPast)
      case .kind:
        let left = lhs.values?.contentType?.identifier ?? ""
        let right = rhs.values?.contentType?.identifier ?? ""
        if left != right { return left < right }
        return name(lhs).localizedStandardCompare(name(rhs)) == .orderedAscending
      }
    }
    return sorted.prefix(limit).map { DockFolderEntry(url: $0.url, name: name($0)) }
  }
}

/// The grid that opens above a folder tile.
struct DockFolderView: View {
  let title: String
  let entries: [DockFolderEntry]?
  let onOpen: (URL) -> Void
  let onOpenFolder: () -> Void
  /// The button beside the title: an app folder's adds apps.
  var actionTitle: LocalizedStringKey = "Open in Finder"

  static let columns = 5
  static let cell: CGFloat = 84

  var body: some View {
    VStack(alignment: .leading, spacing: TsukumoTokens.Spacing.sm) {
      HStack {
        Text(verbatim: title).font(.headline)
        Spacer()
        Button(actionTitle, action: onOpenFolder)
      }
      content
    }
    .padding(14)
    .frame(width: CGFloat(Self.columns) * Self.cell + CGFloat(Self.columns - 1) * 8 + 28)
    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
  }

  @ViewBuilder private var content: some View {
    if let entries {
      if entries.isEmpty {
        Text("This folder is empty.").foregroundStyle(.secondary)
      } else {
        ScrollView {
          LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.cell), spacing: 8), count: Self.columns)) {
            ForEach(entries) { entry in
              item(entry)
            }
          }
        }
        .frame(maxHeight: 340)
        .fixedSize(horizontal: false, vertical: entries.count <= Self.columns * 3)
      }
    } else {
      Text(
        """
        Tsukumo cannot read this folder. You can allow it in System Settings → Privacy & \
        Security → Files and Folders.
        """
      )
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func item(_ entry: DockFolderEntry) -> some View {
    Button {
      onOpen(entry.url)
    } label: {
      VStack(spacing: 4) {
        Image(nsImage: NSWorkspace.shared.icon(forFile: entry.url.path))
          .resizable()
          .frame(width: 48, height: 48)
        Text(verbatim: entry.name)
          .font(.caption)
          .lineLimit(2)
          .multilineTextAlignment(.center)
      }
      .frame(width: Self.cell)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onDrag { NSItemProvider(contentsOf: entry.url) ?? NSItemProvider() }
    .help(Text(verbatim: entry.name))
  }
}
