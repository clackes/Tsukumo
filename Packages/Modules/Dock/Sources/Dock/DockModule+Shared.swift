// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import ModuleKit

/// The dock's side of the shared list of apps (`FavoriteApps`).
extension DockItems {
  /// The apps kept in the dock, on the bar or in an app folder, in order.
  static func favorites(in items: [DockItem]) -> [String] {
    FavoriteApps.unique(
      items.flatMap { item -> [String] in
        switch item {
        case .app(let bundleID): [bundleID]
        case .appFolder(_, _, let apps): apps
        default: []
        }
      })
  }

  /// The dock with exactly `favorites`: apps no longer in the list leave the bar and the
  /// folders, new ones join the kept apps, and those on the bar take the list's order.
  /// Everything else stays where it is.
  static func applying(_ favorites: [String], to items: [DockItem]) -> [DockItem] {
    let wanted = Set(favorites + [finder])
    var result = items.compactMap { item -> DockItem? in
      switch item {
      case .app(let bundleID): return wanted.contains(bundleID) ? item : nil
      case .appFolder(let id, let name, let apps):
        let kept = apps.filter(wanted.contains)
        return kept.isEmpty ? nil : .appFolder(id: id, name: name, apps: kept)
      default: return item
      }
    }
    let present = Set(Self.favorites(in: result))
    for app in favorites where !present.contains(app) { result = pinning(app, in: result) }
    let slots = result.indices.filter { index in
      if case .app(let bundleID) = result[index] { return bundleID != finder }
      return false
    }
    let onBar = Set(slots.map { result[$0] })
    let ordered = favorites.map(DockItem.app).filter(onBar.contains)
    for (slot, app) in zip(slots, ordered) { result[slot] = app }
    return normalized(result)
  }

  /// The list to use when the dock starts. `known` is the dock's apps when it last agreed
  /// with the list: what changed on either side since then is kept (an older Tsukumo
  /// changes the dock without knowing of the list).
  static func merging(dock: [String], known: [String], shared: [String]) -> [String] {
    guard dock != known else { return shared }
    let removed = Set(known).subtracting(shared)
    return FavoriteApps.unique(dock.filter { !removed.contains($0) } + shared.filter { !known.contains($0) })
  }
}

extension DockModule {
  private static let knownAppsKey = "knownApps"

  var favorites: FavoriteApps { context.settings.shared(FavoriteApps.self) }
  var widgetLook: SharedWidgetLook { context.settings.shared(SharedWidgetLook.self) }

  /// The saved dock brought up to date with the shared list; a new dock's apps join it.
  func joinFavorites(_ items: [DockItem], isNew: Bool) -> [DockItem] {
    let dock = DockItems.favorites(in: items)
    guard !isNew else { return DockItems.applying(dock + favorites.apps, to: items) }
    let known: [String] = context.settings.value(forKey: Self.knownAppsKey, moduleID: context.moduleID) ?? dock
    return DockItems.applying(
      DockItems.merging(dock: dock, known: known, shared: favorites.apps), to: items)
  }

  /// The dock's apps changed: so does the list.
  func shareFavorites() {
    let apps = DockItems.favorites(in: items)
    favorites.replace(with: apps)
    try? context.settings.set(apps, forKey: Self.knownAppsKey, moduleID: context.moduleID)
  }

  /// Changes made elsewhere, to the list or to the widgets' look. Observation only.
  func observeShared() {
    withObservationTracking {
      _ = favorites.apps
      _ = widgetLook.look
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self, self.bar != nil else { return }
        self.observeShared()
        self.takeShared()
      }
    }
  }

  private func takeShared() {
    if favorites.apps != DockItems.favorites(in: items) {
      changeItems(DockItems.applying(favorites.apps, to: items))
    }
    if widgetLook.look != preferences.widgetLook {
      var new = preferences
      new.widgetLook = widgetLook.look
      apply(new)
    }
  }
}
