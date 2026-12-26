// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import SwiftUI

/// NotchNook's size offsets: the open island can be made wider (−24…+80 pt) or taller
/// (−12…+24 pt), and the closed notch wider or taller (−24…+24 pt each), all 0 by default.
/// The closed offsets change the notch the island is drawn around, so every closed
/// shape, the hover zone and the open island's notch band follow them.
struct IslandSizeOffsets: Codable, Equatable, Sendable {
  var openWidth: CGFloat = 0
  var openHeight: CGFloat = 0
  var closedWidth: CGFloat = 0
  var closedHeight: CGFloat = 0

  static let zero = IslandSizeOffsets()
  static let openWidthRange: ClosedRange<CGFloat> = -24...80
  static let openHeightRange: ClosedRange<CGFloat> = -12...24
  static let closedRange: ClosedRange<CGFloat> = -24...24

  var clamped: IslandSizeOffsets {
    IslandSizeOffsets(
      openWidth: Self.clamp(openWidth, Self.openWidthRange),
      openHeight: Self.clamp(openHeight, Self.openHeightRange),
      closedWidth: Self.clamp(closedWidth, Self.closedRange),
      closedHeight: Self.clamp(closedHeight, Self.closedRange))
  }

  /// Height of the open island's body under the notch band.
  var bodyHeight: CGFloat { IslandGeometry.expandedBodyHeight + clamped.openHeight }

  /// The notch the island is drawn around: the physical one made wider or taller,
  /// still centred on the camera and hanging from the top edge. A screen without a
  /// notch keeps its pill.
  func closedNotch(_ notch: NotchMetrics) -> NotchMetrics {
    let offsets = clamped
    guard notch.isPhysical, offsets.closedWidth != 0 || offsets.closedHeight != 0 else { return notch }
    let width = max(notch.rect.width + offsets.closedWidth, 1).rounded()
    let height = max(notch.rect.height + offsets.closedHeight, 1).rounded()
    let rect = CGRect(
      x: (notch.rect.midX - width / 2).rounded(), y: notch.rect.maxY - height, width: width, height: height)
    return NotchMetrics(rect: rect, isPhysical: true)
  }

  private static func clamp(_ value: CGFloat, _ range: ClosedRange<CGFloat>) -> CGFloat {
    guard value.isFinite else { return 0 }
    return min(max(value, range.lowerBound), range.upperBound).rounded()
  }
}

extension IslandModule {
  /// Saves the offsets and redraws the island around them.
  func setSizeOffsets(_ offsets: IslandSizeOffsets) {
    let offsets = offsets.clamped
    guard model?.sizeOffsets != offsets else { return }
    model?.sizeOffsets = offsets
    try? context.settings.set(offsets, forKey: "sizeOffsets", moduleID: Self.descriptor.id)
    panel?.relayout()
  }
}

/// Settings → Island → Size.
struct IslandSizeSection: View {
  let model: IslandModel?
  let module: IslandModule

  var body: some View {
    Section {
      slider("Open island width", \.openWidth, IslandSizeOffsets.openWidthRange)
      slider("Open island height", \.openHeight, IslandSizeOffsets.openHeightRange)
      slider("Closed notch width", \.closedWidth, IslandSizeOffsets.closedRange)
      slider("Closed notch height", \.closedHeight, IslandSizeOffsets.closedRange)
      Button("Default Size") { module.setSizeOffsets(.zero) }
        .disabled(offsets == .zero)
    } header: {
      Text("Size")
    } footer: {
      Text(
        """
        Points added to or taken from each side's total. The closed notch can be drawn a little wider or \
        taller than the camera's, for example to match a scaled resolution.
        """)
    }
  }

  private var offsets: IslandSizeOffsets { model?.sizeOffsets ?? .zero }

  private func slider(
    _ title: LocalizedStringKey, _ path: WritableKeyPath<IslandSizeOffsets, CGFloat>, _ range: ClosedRange<CGFloat>
  ) -> some View {
    LabeledContent {
      HStack {
        Slider(
          value: Binding(
            get: { offsets[keyPath: path] },
            set: { value in
              var changed = offsets
              changed[keyPath: path] = value
              module.setSizeOffsets(changed)
            }),
          in: range, step: 1
        )
        .frame(minWidth: 140)
        Text(verbatim: Self.label(offsets[keyPath: path])).monospacedDigit().frame(minWidth: 56, alignment: .trailing)
      }
    } label: {
      Text(title)
    }
  }

  /// "0 pt", "+8 pt", "−12 pt".
  static func label(_ value: CGFloat) -> String {
    let points = Int(value.rounded())
    if points > 0 { return "+\(points) pt" }
    if points < 0 { return "−\(-points) pt" }
    return "0 pt"
  }
}
