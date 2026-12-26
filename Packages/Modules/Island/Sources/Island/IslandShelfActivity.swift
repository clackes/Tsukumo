// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// NotchNook's tray live activity: while files wait on the Shelf and nothing else is in
/// the closed notch (the lock, music, a notice), a tray and their count sit beside it.
/// Off by default, so the notch stays closed as before.
extension IslandModule {
  func setShelfActivityEnabled(_ value: Bool) {
    guard let model, model.shelfActivityEnabled != value else { return }
    model.shelfActivityEnabled = value
    try? context.settings.set(value, forKey: "shelfActivityEnabled", moduleID: Self.descriptor.id)
    update()
  }
}

/// Settings → Island → Shelf.
struct IslandShelfActivityToggle: View {
  let module: IslandModule
  let isOn: Bool

  var body: some View {
    Toggle(
      "Show the files waiting in the closed notch",
      isOn: Binding(get: { isOn }, set: { module.setShelfActivityEnabled($0) }))
  }
}
