// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

/// The groups of an app's menu, as DockFix's Context Menus: each can be turned off and
/// the order is the user's (DockFix's default order, every group on).
enum DockAppMenuSection: String, Codable, CaseIterable, Sendable {
  /// Its open windows (needs Accessibility).
  case windows
  /// The app's own commands: System Settings' panes.
  case appCommands
  /// Show All Windows, Minimize, Hide.
  case windowActions
  case quit
  /// Keep in Dock (or Remove from Dock), Never Show in Dock, Show in Finder.
  case keep
  case badge
  case icon

  var title: LocalizedStringKey {
    switch self {
    case .windows: "Open windows"
    case .appCommands: "App commands"
    case .windowActions: "Show All Windows, Minimize, Hide"
    case .quit: "Quit"
    case .keep: "Keep in Dock, Show in Finder"
    case .badge: "Notification badge"
    case .icon: "Change Icon"
    }
  }
}

/// The sections' order and the ones turned off. A section unknown to this version is
/// dropped; one missing from a save (added later) takes its default place.
struct DockAppMenuLayout: Codable, Equatable, Sendable {
  private(set) var order: [DockAppMenuSection]
  private(set) var off: Set<DockAppMenuSection>

  init(order: [DockAppMenuSection] = DockAppMenuSection.allCases, off: Set<DockAppMenuSection> = []) {
    self.order = Self.complete(order)
    self.off = off
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let order = (try? container.decodeIfPresent([String].self, forKey: .order)) ?? []
    let off = (try? container.decodeIfPresent([String].self, forKey: .off)) ?? []
    self.init(
      order: order.compactMap(DockAppMenuSection.init(rawValue:)),
      off: Set(off.compactMap(DockAppMenuSection.init(rawValue:))))
  }

  /// The sections shown, in order.
  var shown: [DockAppMenuSection] { order.filter { !off.contains($0) } }

  func isOn(_ section: DockAppMenuSection) -> Bool { !off.contains(section) }

  mutating func set(_ section: DockAppMenuSection, on: Bool) {
    if on { off.remove(section) } else { off.insert(section) }
  }

  /// One place up (negative) or down; nothing past either end.
  mutating func move(_ section: DockAppMenuSection, by offset: Int) {
    guard let from = order.firstIndex(of: section), order.indices.contains(from + offset) else { return }
    order.swapAt(from, from + offset)
  }

  /// Every section once: the given order, then each missing one after the section that
  /// comes before it by default (at the start when none is there).
  static func complete(_ order: [DockAppMenuSection]) -> [DockAppMenuSection] {
    var seen = Set<DockAppMenuSection>()
    var result = order.filter { seen.insert($0).inserted }
    let all = DockAppMenuSection.allCases
    for (index, section) in all.enumerated() where !seen.contains(section) {
      let previous = all[..<index].last { result.contains($0) }
      result.insert(section, at: previous.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
    }
    return result
  }

  /// DockFix's section names (`appMenuSectionOrder`, read from its binary on 23 Dec
  /// 2026): its "windows" holds the window actions and Quit; its Open Recent and
  /// browser profiles have no match here.
  static let dockFixSections: [String: [DockAppMenuSection]] = [
    "windowList": [.windows], "appCommands": [.appCommands], "windows": [.windowActions, .quit],
    "placement": [.keep], "notificationBadge": [.badge], "customIcon": [.icon],
  ]

  /// DockFix's order, every group on; nil for an empty list (its default order).
  init?(dockFixOrder names: [String]) {
    let order = names.flatMap { Self.dockFixSections[$0] ?? [] }
    guard !order.isEmpty else { return nil }
    self.init(order: order)
  }

  /// `item`, and `alternate` in its place while Option is held, as Apple's Dock shows
  /// Force Quit and Hide Others.
  @MainActor
  static func add(_ item: NSMenuItem, orWithOption alternate: NSMenuItem, to menu: NSMenu) {
    item.keyEquivalentModifierMask = []
    alternate.keyEquivalentModifierMask = .option
    alternate.isAlternate = true
    menu.addItem(item)
    menu.addItem(alternate)
  }

  /// A section's items after a separator, its own leading and trailing separators
  /// dropped; an empty section adds nothing.
  @MainActor
  static func append(_ part: NSMenu, to menu: NSMenu) {
    var items = part.items
    part.removeAllItems()
    while items.first?.isSeparatorItem == true { items.removeFirst() }
    while items.last?.isSeparatorItem == true { items.removeLast() }
    guard !items.isEmpty else { return }
    if !menu.items.isEmpty { menu.addItem(.separator()) }
    items.forEach(menu.addItem)
  }
}

extension DockModule {
  /// One section of an app's menu. The window actions and Quit need the app running.
  func addAppMenuSection(_ section: DockAppMenuSection, tile: DockTile, bundleID: String, to menu: NSMenu) {
    switch section {
    case .windows:
      if tile.isRunning { addWindows(of: bundleID, to: menu) }
    case .appCommands:
      addSettingsPanes(of: bundleID, to: menu)
    case .windowActions:
      if tile.isRunning { addWindowActions(bundleID: bundleID, to: menu) }
    case .quit:
      guard tile.isRunning else { return }
      let apps = { NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) }
      DockAppMenuLayout.add(
        DockMenuItem("Quit") { apps().forEach { $0.terminate() } },
        orWithOption: DockMenuItem("Force Quit") { apps().forEach { $0.forceTerminate() } }, to: menu)
    case .keep: addKeepItems(tile: tile, bundleID: bundleID, to: menu)
    case .badge: addBadgeMenu(bundleID: bundleID, to: menu)
    case .icon: addIconItems(bundleID: bundleID, to: menu)
    }
  }

  private func addWindowActions(bundleID: String, to menu: NSMenu) {
    for (title, action) in [("Show All Windows", DockClickAction.showAllWindows), ("Minimize", .minimize)] {
      menu.addItem(DockMenuItem(title) { [weak self] in self?.perform(action, bundleID: bundleID) })
    }
    DockAppMenuLayout.add(
      DockMenuItem("Hide") {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).forEach { $0.hide() }
      },
      orWithOption: DockMenuItem("Hide Others") { [weak self] in self?.perform(.hideOthers, bundleID: bundleID) },
      to: menu)
  }

  private func addKeepItems(tile: DockTile, bundleID: String, to menu: NSMenu) {
    if bundleID != DockItems.finder {
      menu.addItem(
        DockMenuItem(tile.isPinned ? "Remove from Dock" : "Keep in Dock") { [weak self] in
          self?.setPinned(!tile.isPinned, bundleID: bundleID)
        })
      menu.addItem(DockMenuItem("Never Show in Dock") { [weak self] in self?.neverShow(bundleID) })
    }
    menu.addItem(
      DockMenuItem("Show in Finder") {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
      })
  }
}

/// Settings → Dock → App Menus: each section on or off, moved with the arrows.
struct DockAppMenuRows: View {
  @Binding var layout: DockAppMenuLayout

  var body: some View {
    Section {
      ForEach(Array(layout.order.enumerated()), id: \.element) { index, section in
        LabeledContent {
          HStack(spacing: 4) {
            Button {
              layout.move(section, by: -1)
            } label: {
              Image(systemName: "chevron.up")
            }
            .disabled(index == 0)
            .accessibilityLabel(Text("Move Up"))
            Button {
              layout.move(section, by: 1)
            } label: {
              Image(systemName: "chevron.down")
            }
            .disabled(index == layout.order.count - 1)
            .accessibilityLabel(Text("Move Down"))
            Toggle(isOn: Binding(get: { layout.isOn(section) }, set: { layout.set(section, on: $0) })) {
              Text(section.title)
            }
            .labelsHidden()
          }
          .buttonStyle(.borderless)
        } label: {
          Text(section.title)
        }
      }
      Button("Restore Defaults") { layout = DockAppMenuLayout() }
        .disabled(layout == DockAppMenuLayout())
    } header: {
      Text("App Menus")
    } footer: {
      Text(
        """
        What an app's right-click menu lists, in this order; the arrows move a group. Open windows \
        and Minimize need Accessibility.
        """)
    }
  }
}
