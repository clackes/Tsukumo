// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

/// `clack.sounds`: pause and resume the key sounds from an island or the Dock.
struct ClackWidget: View {
  let size: WidgetSize
  let model: ClackModel
  let toggle: @MainActor () -> Void

  var body: some View {
    WidgetTile(symbol: "keyboard.fill", title: Text("Keyboard Sounds"), tint: .orange) {
      if size.columns > 1 {
        HStack(alignment: .bottom) {
          VStack(alignment: .leading, spacing: 0) {
            state.font(.system(size: 20, weight: .semibold, design: .rounded))
            detail.font(.caption).foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer(minLength: TsukumoTokens.Spacing.xs)
          button(diameter: 26)
        }
      } else {
        VStack(alignment: .leading, spacing: 1) {
          button(diameter: 24)
          state.font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
      }
    }
  }

  private var state: Text {
    model.isPaused ? Text("Paused") : Text("On")
  }

  /// The sound in use, or why there is none.
  private var detail: Text {
    if model.tapUnavailable { return Text("Needs Input Monitoring") }
    if let id = model.mechvibesID, let pack = model.importedPacks.first(where: { $0.id == id }) {
      return Text(verbatim: pack.name)
    }
    if model.usesCustomSound, let name = model.customSoundName { return Text(verbatim: name) }
    return Text(model.pack.title)
  }

  private func button(diameter: CGFloat) -> some View {
    Button(action: toggle) {
      Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
        .font(.system(size: diameter * 0.42, weight: .bold))
        .frame(width: diameter, height: diameter)
        .background(.orange.opacity(model.isPaused ? 0.85 : 0.35), in: Circle())
        .foregroundStyle(.white)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(model.isPaused ? Text("Resume the key sounds") : Text("Pause the key sounds"))
  }
}
