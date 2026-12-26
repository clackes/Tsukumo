// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// One dock the user can switch to: its items and its settings (phase 5).
struct DockProfile: Codable, Equatable, Identifiable, Sendable {
  var id: UUID
  var name: String
  var items: [DockItem]
  var settings: DockSettings
}

/// The saved docks and which one is in use (DESIGN.md §2.2.3, phase 5). The dock in
/// use lives in the module's `items` and `settings`, as without profiles; its copy
/// here is brought up to date before every switch and export. Pure, so it is tested.
struct DockProfiles: Codable, Equatable, Sendable {
  var active: UUID?
  var list: [DockProfile] = []
  /// The profile used while an external display is connected (DockFix's display rule),
  /// and the one it replaced, to come back to when the last external display goes.
  var withDisplay: UUID?
  var beforeDisplay: UUID?
  /// Times when a profile comes in by itself, and the latest one that came (or the last
  /// edit), so each time switches once and a profile chosen by hand stays until the next.
  var schedule: [DockProfileTime] = []
  var scheduleApplied: Date?

  init() {}

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    list = (try? container.decodeIfPresent([DockProfile].self, forKey: .list)) ?? []
    let known = Set(list.map(\.id))
    let saved = { (key: CodingKeys) in
      (try? container.decodeIfPresent(UUID.self, forKey: key)).flatMap { id in
        known.contains(id) ? id : nil
      }
    }
    active = saved(.active)
    withDisplay = saved(.withDisplay)
    beforeDisplay = saved(.beforeDisplay)
    schedule = ((try? container.decodeIfPresent([DockProfileTime].self, forKey: .schedule)) ?? [])
      .filter { known.contains($0.profile) }
    scheduleApplied = try? container.decodeIfPresent(Date.self, forKey: .scheduleApplied)
  }

  /// The profile whose time came since the last one, once; nil when none came or it is
  /// already in use.
  mutating func profile(forTimeAt now: Date, calendar: Calendar) -> UUID? {
    guard let latest = DockSchedule.latest(schedule, atOrBefore: now, calendar: calendar),
      latest.date > scheduleApplied ?? .distantPast
    else { return nil }
    scheduleApplied = latest.date
    let target = latest.time.profile
    return target != active && profile(target) != nil ? target : nil
  }

  /// New times, from the next one on: an edit never switches the dock by itself.
  mutating func setSchedule(_ times: [DockProfileTime], now: Date) {
    let known = Set(list.map(\.id))
    schedule = times.filter { known.contains($0.profile) }
    scheduleApplied = now
  }

  /// What a change of displays asks for: the display profile once an external display
  /// is there (remembering the profile it replaces), the remembered one when the last
  /// external display goes. Nil: stay with the dock in use.
  mutating func profile(forDisplays hasExternal: Bool) -> UUID? {
    if hasExternal {
      guard let target = withDisplay, beforeDisplay == nil, active != target, profile(target) != nil else {
        return nil
      }
      beforeDisplay = active
      return target
    }
    guard let back = beforeDisplay else { return nil }
    beforeDisplay = nil
    return back != active && profile(back) != nil ? back : nil
  }

  func profile(_ id: UUID) -> DockProfile? {
    list.first { $0.id == id }
  }

  /// Keeps the dock in use in the active profile.
  mutating func store(items: [DockItem], settings: DockSettings) {
    guard let index = list.firstIndex(where: { $0.id == active }) else { return }
    list[index].items = items
    list[index].settings = settings
  }

  /// The first time, the dock in use becomes a profile of its own ("Main"), so there
  /// is something to switch back to; later its profile is brought up to date.
  mutating func keepCurrent(items: [DockItem], settings: DockSettings) {
    guard active == nil else {
      store(items: items, settings: settings)
      return
    }
    let main = DockProfile(id: UUID(), name: uniqueName("Main"), items: items, settings: settings)
    list.append(main)
    active = main.id
  }

  /// A new profile that starts as a copy of the dock in use and becomes the active one.
  @discardableResult
  mutating func add(name: String, items: [DockItem], settings: DockSettings, id: UUID = UUID()) -> DockProfile {
    keepCurrent(items: items, settings: settings)
    let profile = DockProfile(id: id, name: uniqueName(name), items: items, settings: settings)
    list.append(profile)
    active = profile.id
    return profile
  }

  /// A profile read from a file, added beside the others without switching to it.
  @discardableResult
  mutating func adding(
    imported file: DockProfileFile, items: [DockItem], settings: DockSettings, id: UUID = UUID()
  ) -> DockProfile {
    keepCurrent(items: items, settings: settings)
    let profile = DockProfile(id: id, name: uniqueName(file.name), items: file.items, settings: file.settings.clamped)
    list.append(profile)
    return profile
  }

  /// Removes a profile other than the one in use. With one profile left there is
  /// nothing to switch to, so the profiles end and the dock stays as it is.
  mutating func remove(_ id: UUID) {
    guard id != active else { return }
    list.removeAll { $0.id == id }
    if withDisplay == id { withDisplay = nil }
    if beforeDisplay == id { beforeDisplay = nil }
    schedule.removeAll { $0.profile == id }
    if list.count < 2 {
      list = []
      active = nil
      withDisplay = nil
      beforeDisplay = nil
      schedule = []
    }
  }

  mutating func rename(_ id: UUID, to name: String) {
    guard let index = list.firstIndex(where: { $0.id == id }) else { return }
    let others = DockProfiles(list: list.filter { $0.id != id })
    list[index].name = others.uniqueName(name)
  }

  private init(list: [DockProfile]) {
    self.list = list
  }

  /// The name trimmed, "Dock" if empty, with a number if another profile has it.
  func uniqueName(_ wanted: String) -> String {
    let base = wanted.trimmingCharacters(in: .whitespacesAndNewlines)
    let name = base.isEmpty ? "Dock" : String(base.prefix(40))
    let taken = Set(list.map { $0.name.lowercased() })
    guard taken.contains(name.lowercased()) else { return name }
    var number = 2
    while taken.contains("\(name) \(number)".lowercased()) { number += 1 }
    return "\(name) \(number)"
  }

  /// The settings to use when switching to a profile: the profile's, except whether
  /// and how Apple's Dock is hidden, the screen and the players outside the bar, which
  /// belong to this Mac rather than to a dock.
  static func settings(loading profile: DockSettings, over current: DockSettings) -> DockSettings {
    var settings = profile.clamped
    settings.hidesSystemDock = current.hidesSystemDock
    settings.hidesInFullScreen = current.hidesInFullScreen
    settings.systemDockEdge = current.systemDockEdge
    settings.floatingPlayer = current.floatingPlayer
    settings.screen = current.screen
    settings.menuBarPlayer = current.menuBarPlayer
    return settings
  }
}

/// A profile as a file, to keep or to move to another Mac. Icons and the
/// mark's picture chosen by the user stay on this Mac: elsewhere apps show their own.
struct DockProfileFile: Codable, Equatable, Sendable {
  static let kindName = "tsukumo.dock.profile"

  var kind = Self.kindName
  var version = 1
  var name: String
  var items: [DockItem]
  var settings: DockSettings

  init(profile: DockProfile) {
    name = profile.name
    items = profile.items
    settings = profile.settings
    settings.customIcons = [:]
    settings.look = settings.look.withoutPicture
  }

  func encoded() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(self)
  }

  /// A profile read from a file; nil if the file is something else.
  static func decode(_ data: Data) -> DockProfileFile? {
    guard let file = try? JSONDecoder().decode(DockProfileFile.self, from: data), file.kind == kindName else {
      return nil
    }
    return file
  }
}
