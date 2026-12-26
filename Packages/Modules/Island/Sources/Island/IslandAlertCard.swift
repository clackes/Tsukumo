// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

/// NotchNook's cards under the notch: an alert that comes with buttons ("Timer
/// finished" with Repeat and Stop) shows its symbol, its title and the buttons, in the
/// track peek's 77 pt height, 360 pt wide. A press goes back to the sender (`respond`).
struct IslandAlertCard: View {
  let alert: NotchAlert
  let notchHeight: CGFloat
  let respond: (String) -> Void

  var body: some View {
    VStack(spacing: 0) {
      Color.clear.frame(height: notchHeight)
      HStack(spacing: 10) {
        Image(systemName: alert.symbol)
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(alert.tint.color)
          .frame(width: 32, height: 32)
          .background(alert.tint.color.opacity(0.18), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
          .accessibilityHidden(true)
        MarqueeText(alert.title, font: .system(size: 12.5, weight: .semibold))
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 4)
        HStack(spacing: 6) {
          ForEach(alert.actions) { button($0) }
        }
        // The buttons keep their words; the title gives way.
        .fixedSize()
      }
      .foregroundStyle(.white)
      .padding(.horizontal, 16)
      .frame(height: IslandGeometry.trackPeekRowHeight - 4)
    }
    .accessibilityElement(children: .contain)
  }

  private func button(_ action: NotchAlert.Action) -> some View {
    Button {
      respond(action.id)
    } label: {
      Label {
        Text(verbatim: action.title)
      } icon: {
        Image(systemName: action.symbol)
      }
      .labelStyle(.titleAndIcon)
      .font(.system(size: 11, weight: .semibold))
      .padding(.horizontal, 10)
      .frame(height: 24)
      .foregroundStyle(action.isPrimary ? Color.black : Color.white)
      .background(action.isPrimary ? alert.tint.color : Color.white.opacity(0.16), in: Capsule())
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
  }
}
