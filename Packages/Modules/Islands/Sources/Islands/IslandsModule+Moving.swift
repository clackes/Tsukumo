// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit

/// Moving the islands (press and hold, then drag; or Settings → Edge Islands). There is
/// one island per edge: dropped on the other one's edge, the two change places.
extension IslandsModule {
  /// Posted when an island was moved, so an open Settings window shows it.
  static let preferencesChanged = Notification.Name("dev.local.tsukumo.islands.preferencesChanged")

  func move(_ side: EdgeSide, to target: EdgeSide, position: Double) {
    if target != side { swapSides() }
    preferences.setPosition(position, target)
    savePreferences()
    placeIslands()
  }

  /// "Height on the edge" in Settings.
  func setPosition(_ position: Double, for side: EdgeSide) {
    preferences.setPosition(position, side)
    savePreferences()
    placeIslands()
  }

  /// "Swap Left and Right" in Settings.
  func swapIslands() {
    swapSides()
    savePreferences()
    placeIslands()
  }

  func stripMoved(to spot: StripSpot) {
    preferences.stripSpot = spot
    savePreferences()
    NotificationCenter.default.post(name: Self.preferencesChanged, object: self)
  }

  func resetStripPlace() {
    stripMoved(to: StripSpot())
    strip?.spot = StripSpot()
    strip?.layout()
  }

  private func placeIslands() {
    for (side, controller) in controllers {
      controller.position = preferences.position(side)
      controller.settle()
    }
    NotificationCenter.default.post(name: Self.preferencesChanged, object: self)
  }

  /// Everything of one edge goes to the other: widgets, height, shortcut, on or off.
  private func swapSides() {
    let settings = context.settings
    let id = context.moduleID
    let grid = { (side: EdgeSide) in
      self.controllers[side]?.model.board.grid
        ?? IslandsLayout.validated(settings.value(forKey: IslandsLayout.key(side), moduleID: id), side: side)
    }
    let (left, right) = (grid(.left), grid(.right))
    try? settings.set(right, forKey: IslandsLayout.key(.left), moduleID: id)
    try? settings.set(left, forKey: IslandsLayout.key(.right), moduleID: id)
    // The launcher travels with its island: it is not offered again on the left.
    try? settings.set(true, forKey: Self.launcherOfferedKey, moduleID: id)

    controllers = Dictionary(uniqueKeysWithValues: controllers.map { ($0.key.other, $0.value) })
    for (side, controller) in controllers { controller.model.side = side }
    preferences.swapSides()

    hotkeys = Dictionary(uniqueKeysWithValues: hotkeys.map { ($0.key.other, $0.value) })
    let stored = Dictionary(uniqueKeysWithValues: hotkeys.map { ($0.key.rawValue, $0.value) })
    try? settings.set(stored, forKey: Self.hotkeysKey, moduleID: id)
    for side in EdgeSide.allCases { unregisterHotkey(for: side) }
    for side in EdgeSide.allCases { registerHotkey(for: side) }
  }
}

extension EdgeSide {
  var other: EdgeSide { self == .left ? .right : .left }
}
