// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import SwiftUI

/// DockFix's tile corners: "the corner of everything in the dock: widget tiles,
/// generated plates and app icons alike". Tsukumo rounds its widgets' tiles and the
/// plates it draws; apps' icons keep the corners macOS gives them, which a smaller
/// radius could not square.
extension DockSettings {
  /// DockFix's default, at its standard 52 pt tile.
  static let defaultTileCorners = 14.0

  /// The plates' corners as a share of their side.
  var plateCorner: Double? { look.tileCorners.map { $0 / iconSize } }

  /// The widgets' corners where they are drawn: at the catalog's cell, before the
  /// widget is scaled to its tile, so they scale with it as the icons do.
  var widgetCorner: Double? { look.tileCorners.map { $0 * Double(WidgetMetrics.cell) / iconSize } }
}

/// Settings → Dock → Looks: one radius for every tile, or each one's own.
struct DockTileCornerRows: View {
  @Binding var look: DockLook

  var body: some View {
    Toggle(
      isOn: Binding(
        get: { look.tileCorners != nil },
        set: { look.tileCorners = $0 ? DockSettings.defaultTileCorners : nil })
    ) {
      Text("Same corners for every tile")
      Text("Widgets, app folders and websites. Apps' icons keep their own.")
    }
    if let corners = look.tileCorners {
      DockSlider(
        title: "Tile corners", value: Binding(get: { corners }, set: { look.tileCorners = $0 }),
        range: DockLook.tileCornerRange, step: 1
      ) {
        Text(verbatim: "\(Int($0)) pt")
      }
    }
  }
}
