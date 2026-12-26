// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// NotchNook's animation speed: the island opens and closes at the usual pace or
/// stretched to one and a half or twice as long; the springs keep their bounce.
enum IslandAnimationSpeed: String, Codable, CaseIterable, Sendable {
  case standard, slower, slowest

  /// How much longer the frame's spring and the content's take.
  var factor: Double {
    switch self {
    case .standard: 1
    case .slower: 1.5
    case .slowest: 2
    }
  }

  /// The content's spring: the frame's response, so content and shape arrive together.
  var contentAnimation: Animation { .spring(response: 0.4 * factor, dampingFraction: 0.82) }

  var title: LocalizedStringKey {
    switch self {
    case .standard: "Standard"
    case .slower: "Slower"
    case .slowest: "Slowest"
    }
  }
}

extension IslandModule {
  func setAnimationSpeed(_ value: IslandAnimationSpeed) {
    guard let model, model.animationSpeed != value else { return }
    model.animationSpeed = value
    try? context.settings.set(value, forKey: "animationSpeed", moduleID: Self.descriptor.id)
  }
}

/// Settings → Island, under how it opens.
struct IslandAnimationSpeedRow: View {
  let model: IslandModel?
  let module: IslandModule

  var body: some View {
    Picker(
      "Animation speed",
      selection: Binding(get: { model?.animationSpeed ?? .standard }, set: { module.setAnimationSpeed($0) })
    ) {
      ForEach(IslandAnimationSpeed.allCases, id: \.self) { speed in
        Text(speed.title).tag(speed)
      }
    }
  }
}
