// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import SwiftUI

/// The Islands tab of Tsukumo's panel: which islands are on, and the note, the same one
/// the Notes widget shows (the scratchpad of the Vorssaint inventory). Nothing runs while
/// the tab is closed; the note saves itself shortly after typing stops.
struct IslandsPanelView: View {
  let module: IslandsModule
  @Bindable var notes: NotesModel
  @State private var preferences = EdgePreferences()

  var body: some View {
    VStack(alignment: .leading, spacing: PanelMetrics.padding) {
      VStack(alignment: .leading, spacing: 6) {
        PanelSectionTitle(Text("Edge Islands")).padding(.horizontal, 2)
        PanelRows {
          PanelToggleRow(
            symbol: "sidebar.right", title: Text("Right edge"),
            isOn: binding(\.right) { module.setEdge(.right, on: $0) })
          PanelToggleRow(
            symbol: "sidebar.left", title: Text("Left edge"),
            isOn: binding(\.left) { module.setEdge(.left, on: $0) })
          PanelToggleRow(
            symbol: "rectangle.topthird.inset.filled", title: Text("Strip beside the notch"),
            isOn: binding(\.strip) { module.setStrip(on: $0) })
          PanelToggleRow(
            symbol: "pin", title: Text("Always visible"),
            isOn: binding(\.pinned) { module.setPinned($0) })
        }
      }
      VStack(alignment: .leading, spacing: 6) {
        PanelSectionTitle(Text("Notes")).padding(.horizontal, 2)
        TextEditor(text: $notes.text)
          .font(.system(size: 12))
          .scrollContentBackground(.hidden)
          .frame(height: 150)
          .overlay(alignment: .topLeading) {
            if notes.text.isEmpty {
              Text("Write something…").font(.system(size: 12)).foregroundStyle(.tertiary).padding(.leading, 5)
                .allowsHitTesting(false)
            }
          }
          .accessibilityLabel(Text("Notes"))
          .padding(PanelMetrics.rowVerticalInset)
          .panelCard(padded: false)
      }
    }
    .onAppear { preferences = module.preferences }
  }

  /// A switch that changes the module, then shows what the module now holds.
  private func binding(_ key: WritableKeyPath<EdgePreferences, Bool>, set: @escaping (Bool) -> Void) -> Binding<Bool> {
    Binding(
      get: { preferences[keyPath: key] },
      set: { value in
        set(value)
        preferences = module.preferences
      })
  }
}
