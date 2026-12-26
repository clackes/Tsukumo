// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

/// A row of colour swatches, "None" first, and a colour well: the dock's tints and the
/// islands' colour.
public struct TintRow: View {
  private let title: LocalizedStringKey
  private let none: LocalizedStringKey
  private let swatches: [String]
  @Binding private var hex: String?

  public init(_ title: LocalizedStringKey, none: LocalizedStringKey, swatches: [String], hex: Binding<String?>) {
    self.title = title
    self.none = none
    self.swatches = swatches
    _hex = hex
  }

  public var body: some View {
    LabeledContent {
      HStack(spacing: 6) {
        swatch(nil)
        ForEach(swatches, id: \.self) { swatch($0) }
        ColorPicker("Other color", selection: custom, supportsOpacity: false)
          .labelsHidden()
      }
    } label: {
      Text(title)
    }
  }

  private func swatch(_ value: String?) -> some View {
    let selected = hex == value
    return Button {
      hex = value
    } label: {
      ZStack {
        Circle().fill(value.flatMap(HexColor.color) ?? Color.clear)
        if value == nil {
          Image(systemName: "slash.circle").foregroundStyle(.secondary)
        }
        Circle().strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.2), lineWidth: selected ? 2 : 1)
      }
      .frame(width: 18, height: 18)
    }
    .buttonStyle(.plain)
    .help(value.map { Text(verbatim: $0) } ?? Text(none))
    .accessibilityLabel(value.map { Text(verbatim: $0) } ?? Text(none))
  }

  /// The colour for the colour well; picking one there sets it.
  private var custom: Binding<Color> {
    Binding(
      get: { hex.flatMap(HexColor.color) ?? Color(.sRGB, red: 0.5, green: 0.5, blue: 0.5) },
      set: { color in
        guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return }
        hex = HexColor.hexString(red: srgb.redComponent, green: srgb.greenComponent, blue: srgb.blueComponent)
      })
  }
}
