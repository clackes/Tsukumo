// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import SwiftUI

/// Where the volume and brightness HUD shows, as NotchNook's two styles: in a row under
/// the notch (Tsukumo's until now), or inline, in the notch line itself: the symbol on
/// the left of the camera, the level on the right, the island no taller than the notch.
public enum IslandHUDStyle: String, Codable, Sendable, CaseIterable {
  case row, inline
}

extension IslandModule {
  func setHUDStyle(_ style: IslandHUDStyle) {
    guard let model, model.hudStyle != style else { return }
    model.hudStyle = style
    try? context.settings.set(style, forKey: "hudStyle", moduleID: Self.descriptor.id)
    update()
  }
}

/// Volume or brightness: symbol and bar just below the notch.
struct IslandHUDRow: View {
  let kind: HUDKind
  let level: Float
  let muted: Bool
  let notchHeight: CGFloat

  var body: some View {
    VStack(spacing: 0) {
      Color.clear.frame(height: notchHeight)
      HStack(spacing: TsukumoTokens.Spacing.sm) {
        Image(systemName: HUDMath.symbol(for: kind, level: level, muted: muted))
          .font(.system(size: 13, weight: .semibold))
          .frame(width: 22)
          .contentTransition(.symbolEffect(.replace))
        GeometryReader { proxy in
          ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.22))
            Capsule().fill(.white)
              .frame(width: max(proxy.size.width * CGFloat(muted ? 0 : level), 0))
          }
        }
        .frame(height: 6)
      }
      .foregroundStyle(.white)
      .padding(.horizontal, TsukumoTokens.Spacing.lg)
      .frame(height: IslandGeometry.lyricsRowHeight - 4, alignment: .top)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(kind == .volume ? "Volume" : "Brightness"))
    .accessibilityValue(Text(verbatim: "\(Int((muted ? 0 : level) * 100))%"))
  }
}

/// The inline HUD's level, in the ear right of the camera.
struct IslandHUDMiniBar: View {
  let level: Float
  let muted: Bool

  static let width: CGFloat = 30

  var body: some View {
    ZStack(alignment: .leading) {
      Capsule().fill(.white.opacity(0.22))
      Capsule().fill(.white).frame(width: Self.width * CGFloat(muted ? 0 : min(max(level, 0), 1)))
    }
    .frame(width: Self.width, height: 5)
    .accessibilityElement()
    .accessibilityValue(Text(verbatim: "\(Int((muted ? 0 : level) * 100))%"))
  }
}
