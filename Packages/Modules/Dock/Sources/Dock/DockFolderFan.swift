// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

/// How a folder in the dock opens, as DockFix's folder modes and Apple's Dock "View
/// content as": a grid above the tile, a fan of files rising from it, the grid in the
/// middle of the screen over the desktop blurred (DockFix's "centred"), or the folder's
/// own Finder window.
enum DockFolderStyle: String, Codable, CaseIterable, Sendable {
  case grid, fan, centered, finder

  var title: String {
    switch self {
    case .grid: "Grid"
    case .fan: "Fan"
    case .centered: "Center of the Screen"
    case .finder: "Finder Window"
    }
  }
}

extension DockSettings {
  /// How the folder opens; a fan only at the bottom edge (it rises from the tile), a
  /// grid along the sides.
  func folderStyle(_ path: String) -> DockFolderStyle {
    let style = folderStyles[path] ?? .grid
    return style == .fan && edge != .bottom ? .grid : style
  }
}

/// The fan: the folder's first files rising from the tile along a gentle arc that
/// bends right, the nearest file first, each with its name on a dark pill to the left;
/// at the top, the folder in Finder ("More in Finder" when it holds more). The icons'
/// column starts over the tile's centre: the view is as wide on each side of it.
struct DockFanView: View {
  let entries: [DockFolderEntry]
  /// The folder holds more files than those shown.
  let hasMore: Bool
  let onOpen: (URL) -> Void
  let onOpenFolder: () -> Void

  static let limit = 12
  static let icon: CGFloat = 48
  static let row: CGFloat = 54
  static let label: CGFloat = 180
  /// The arc's radius: the top of a full fan leans about 20° and 100 pt right.
  static let radius: CGFloat = 1600

  @State private var hovered: String?

  /// Where the file `index` (0 nearest the tile) sits, from the bottom of the icons'
  /// column, and how much it leans, in degrees clockwise.
  static func place(_ index: Int) -> (offset: CGSize, degrees: Double) {
    let angle = (CGFloat(index) + 0.5) * row / radius
    let offset = CGSize(width: radius * (1 - cos(angle)), height: radius * sin(angle))
    return (offset, Double(angle) * 180 / .pi)
  }

  private var half: CGFloat { Self.label + 8 + Self.icon / 2 }
  private var height: CGFloat { CGFloat(entries.count + 1) * Self.row + 12 }

  var body: some View {
    ZStack(alignment: .topLeading) {
      ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
        let place = Self.place(index)
        fanRow(entry)
          .rotationEffect(.degrees(place.degrees), anchor: UnitPoint(x: half / rowWidth, y: 0.5))
          .position(x: half + place.offset.width + (rowWidth / 2 - half), y: height - place.offset.height)
      }
      let top = Self.place(entries.count)
      folderButton
        .rotationEffect(.degrees(top.degrees))
        .position(x: half + top.offset.width, y: height - top.offset.height)
    }
    .frame(width: half * 2, height: height)
  }

  private var rowWidth: CGFloat { Self.label + 8 + Self.icon }

  private func fanRow(_ entry: DockFolderEntry) -> some View {
    Button {
      onOpen(entry.url)
    } label: {
      HStack(spacing: 8) {
        Spacer(minLength: 0)
        Text(verbatim: entry.name)
          .font(.system(size: 12, weight: .medium))
          .foregroundStyle(.white)
          .lineLimit(1)
          .truncationMode(.middle)
          .padding(.horizontal, 9)
          .padding(.vertical, 3)
          .background(Capsule().fill(hovered == entry.id ? Color.accentColor : Color.black.opacity(0.6)))
        Image(nsImage: NSWorkspace.shared.icon(forFile: entry.url.path))
          .resizable()
          .frame(width: Self.icon, height: Self.icon)
      }
      .frame(width: rowWidth, height: Self.row)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 ? entry.id : (hovered == entry.id ? nil : hovered) }
    .onDrag { NSItemProvider(contentsOf: entry.url) ?? NSItemProvider() }
    .accessibilityLabel(Text(verbatim: entry.name))
  }

  private var folderButton: some View {
    Button(action: onOpenFolder) {
      HStack(spacing: 6) {
        Image(systemName: "arrow.up.forward.circle.fill")
          .font(.system(size: 22))
          .symbolRenderingMode(.palette)
          .foregroundStyle(.white, Color.black.opacity(0.6))
        if hasMore {
          Text("More in Finder")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.black.opacity(0.6)))
        }
      }
    }
    .buttonStyle(.plain)
    .help(Text("Open in Finder"))
    .accessibilityLabel(Text("Open in Finder"))
  }
}
