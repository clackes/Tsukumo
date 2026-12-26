// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import SwiftUI

/// The search field over the panel's copies, with one chip per kind in the history
/// when there is more than one (NotchNook's type filters).
struct ClipboardSearchField: View {
  @Binding var query: String
  @Binding var kind: ClipboardEntry.Kind?
  let kinds: [ClipboardEntry.Kind]
  /// The tab opens with the cursor here (NotchNook's "search on open").
  var focusesOnAppear = false
  /// Return in the field.
  var submit: () -> Void = {}
  @FocusState private var focused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
        TextField(text: $query, prompt: Text("Search copies")) { Text("Search copies") }
          .textFieldStyle(.plain)
          .font(.system(size: 12))
          .focused($focused)
          .onSubmit(submit)
        if !query.isEmpty {
          Button {
            query = ""
          } label: {
            Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(.secondary)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(Text("Clear search"))
        }
      }
      if kinds.count > 1 {
        HStack(spacing: 4) {
          chip(nil)
          ForEach(kinds, id: \.self) { chip($0) }
        }
      }
    }
    .padding(.horizontal, PanelMetrics.rowHorizontalInset)
    .padding(.vertical, PanelMetrics.rowVerticalInset + 2)
    .task {
      if focusesOnAppear { focused = true }
    }
    .onChange(of: kinds) { _, kinds in
      // A kind whose last copy went shows everything again.
      if let kind, !kinds.contains(kind) { self.kind = nil }
    }
  }

  private func chip(_ value: ClipboardEntry.Kind?) -> some View {
    let isOn = kind == value
    return Button {
      withAnimation(.snappy) { kind = value }
    } label: {
      Group {
        if let value {
          Image(systemName: value.symbol)
        } else {
          Text("All")
        }
      }
      .font(.system(size: 10, weight: .semibold))
      .padding(.horizontal, 8)
      .frame(height: 20)
      .foregroundStyle(isOn ? Color.white : Color.secondary)
      .background(Capsule().fill(isOn ? Color.teal : Color.primary.opacity(0.08)))
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .help(Self.title(value))
    .accessibilityLabel(Self.title(value))
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }

  static func title(_ kind: ClipboardEntry.Kind?) -> Text {
    switch kind {
    case nil: Text("All copies")
    case .text: Text("Text")
    case .link: Text("Links")
    case .image: Text("Images")
    case .file: Text("Files")
    case .color: Text("Colors")
    }
  }
}
