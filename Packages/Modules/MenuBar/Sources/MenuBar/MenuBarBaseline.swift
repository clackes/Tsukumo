// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// What the menu bar looked like before Tsukumo touched it.
///
/// Hiding works through system preferences (Control Center), which outlive
/// the app: without this record, quitting or deleting Tsukumo would leave
/// icons hidden. Every write first records the original value of the element,
/// only once; `MenuBarModule.stop()` puts the originals back and `start()`
/// applies the user's choices again. Deleting a quit Tsukumo therefore leaves
/// the menu bar exactly as it was.
enum MenuBarBaseline {
  static let systemItemsKey = "menuBar.baseline.systemItems"
  static let applicationsKey = "menuBar.baseline.applications"
  /// The element had no saved value: restoring means removing the key.
  static let absent = -1

  // MARK: Recording

  /// Records the current raw value of a Control Center element, if not recorded yet.
  static func recordSystemItem(_ item: MenuBarSystemItem, current: Int?, in defaults: UserDefaults = .standard) {
    var values = systemItems(in: defaults)
    guard values[item.rawValue] == nil else { return }
    values[item.rawValue] = current ?? absent
    defaults.set(values, forKey: systemItemsKey)
  }

  /// Records the original `isAllowed` of apps about to change (`nil`: not registered yet).
  static func recordApplications(_ ids: Set<String>, states: [String: Bool], in defaults: UserDefaults = .standard) {
    var values = applications(in: defaults)
    var changed = false
    for id in ids where values[id] == nil {
      values[id] = states[id].map { $0 ? 1 : 0 } ?? absent
      changed = true
    }
    if changed { defaults.set(values, forKey: applicationsKey) }
  }

  static func systemItems(in defaults: UserDefaults = .standard) -> [String: Int] {
    defaults.dictionary(forKey: systemItemsKey) as? [String: Int] ?? [:]
  }

  static func applications(in defaults: UserDefaults = .standard) -> [String: Int] {
    defaults.dictionary(forKey: applicationsKey) as? [String: Int] ?? [:]
  }

  /// Before 0.2.0 nothing was recorded: apps hidden through Tsukumo were
  /// visible before (macOS shows them by default).
  static func migrateIfNeeded(in defaults: UserDefaults = .standard) {
    guard defaults.object(forKey: applicationsKey) == nil else { return }
    let hidden = defaults.stringArray(forKey: MenuBarPreferenceKeys.hiddenApplications) ?? []
    defaults.set(Dictionary(uniqueKeysWithValues: hidden.map { ($0, 1) }), forKey: applicationsKey)
  }

  // MARK: Restoring

  /// Apps to show and to hide again to get back to the originals. Apps that
  /// were not registered were visible (macOS default).
  static func applicationsToRestore(_ values: [String: Int]) -> (allow: Set<String>, deny: Set<String>) {
    let deny = Set(values.filter { $0.value == 0 }.keys)
    return (Set(values.keys).subtracting(deny), deny)
  }

  /// Puts the recorded originals back and forgets them. Elements that could
  /// not be restored (Full Disk Access revoked) stay recorded for next time.
  @MainActor
  static func restore(preferences: MenuBarPreferences, in defaults: UserDefaults = .standard) {
    for (raw, value) in systemItems(in: defaults) {
      guard let item = MenuBarSystemItem(rawValue: raw) else { continue }
      MenuBarSystemItems.writeRaw(value == absent ? nil : value, item)
    }
    defaults.removeObject(forKey: systemItemsKey)

    let values = applications(in: defaults)
    guard !values.isEmpty else { return }
    let (allow, deny) = applicationsToRestore(values)
    var failed = false
    for (ids, allowed) in [(allow, true), (deny, false)] where !ids.isEmpty {
      do {
        try preferences.setAllowed(allowed, for: ids, recordingBaseline: false)
      } catch MenuBarPreferenceError.applicationNotRegistered {
        // Nothing to restore: macOS forgot those apps.
      } catch {
        failed = true
      }
    }
    if !failed { defaults.removeObject(forKey: applicationsKey) }
  }
}
