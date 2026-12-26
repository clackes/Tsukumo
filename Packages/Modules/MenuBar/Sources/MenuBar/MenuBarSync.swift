// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

/// Brings Tsukumo's saved choices in line with the real menu bar, after the
/// user changed it elsewhere. Pure functions: called only with the arrow
/// closed, when "hidden for Tsukumo" and "hidden in the bar" must match.
enum MenuBarSync {
  /// Apps hidden for Tsukumo: drops those shown again elsewhere, adds those
  /// hidden elsewhere (so the arrow can recall them too).
  static func hiddenApplications(saved: Set<String>, states: [String: Bool]) -> Set<String> {
    let shownElsewhere = saved.filter { states[$0] == true }
    let hiddenElsewhere = states.filter { !$0.value && !$0.key.hasPrefix("com.apple.") }.keys
    return saved.subtracting(shownElsewhere).union(hiddenElsewhere)
  }

  /// Control Center elements: same rule. Only elements macOS shows by
  /// default count as "hidden by the user"; the others start hidden anyway.
  static func hiddenSystemItems(saved: Set<MenuBarSystemItem>, shown: [MenuBarSystemItem: Bool])
    -> Set<MenuBarSystemItem>
  {
    var result = saved.filter { shown[$0] != true }
    for item in [MenuBarSystemItem.wifi, .bluetooth] where shown[item] == false {
      result.insert(item)
    }
    return result
  }
}
