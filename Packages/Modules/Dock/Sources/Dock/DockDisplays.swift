// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

/// The screen the dock is on, DockFix's "Display" choices (24 Dec 2026).
enum DockDisplay: String, Codable, CaseIterable, Sendable {
  /// "Stays on the screen with the menu bar": the default, as before.
  case primary
  /// "Moves to whichever screen the pointer is on": the pointer pushed against the
  /// dock's edge of another screen brings it there, as with Apple's Dock.
  case pointer
  /// "Stays on one screen you choose." While that screen is not connected the dock
  /// follows the pointer; plugged in again, the dock returns to it.
  case specific
  /// "Built-in display only": the Mac's own screen, whichever has the menu bar. While
  /// it is off (the lid closed) the dock follows the pointer, as with a chosen one.
  case builtIn
}

/// The choice as kept: which way, and for a chosen screen its identifier and name (the
/// name says which one it was while it is not connected).
struct DockDisplayChoice: Codable, Equatable, Sendable {
  var display = DockDisplay.primary
  var uuid: String?
  var name: String?

  init(display: DockDisplay = .primary, uuid: String? = nil, name: String? = nil) {
    self.display = display
    self.uuid = uuid
    self.name = name
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    display = (try? container.decodeIfPresent(DockDisplay.self, forKey: .display)) ?? .primary
    uuid = try? container.decodeIfPresent(String.self, forKey: .uuid)
    name = try? container.decodeIfPresent(String.self, forKey: .name)
  }
}

/// A screen as the choice sees it: the window server's number for it now, the
/// identifier kept across launches, its name and its frame.
struct DockScreen: Equatable, Sendable {
  var id: CGDirectDisplayID
  var uuid: String
  var name: String
  var frame: CGRect
  /// The Mac's own screen, not one plugged in.
  var isBuiltIn = false
}

/// Which screen the dock goes on, and the bands that move it. Pure, so it is tested.
enum DockDisplays {
  /// How deep the band at another screen's edge is, and how long the pointer stays
  /// in it before the dock moves there (a pointer crossing from one screen to the
  /// next passes through in a few milliseconds).
  static let bandDepth: CGFloat = 2
  static let dwell = 0.25

  /// The screen for the choice; `screens` start with the one with the menu bar.
  static func choose(
    _ display: DockDisplay, chosen: String?, current: CGDirectDisplayID?, screens: [DockScreen]
  ) -> DockScreen? {
    guard let primary = screens.first else { return nil }
    switch display {
    case .primary:
      return primary
    case .specific:
      if let match = screens.first(where: { $0.uuid == chosen }) { return match }
      return screens.first { $0.id == current } ?? primary
    case .builtIn:
      return screens.first(where: \.isBuiltIn) ?? screens.first { $0.id == current } ?? primary
    case .pointer:
      return screens.first { $0.id == current } ?? primary
    }
  }

  /// Whether the pointer moves the dock: following it, or the chosen (or built-in) screen
  /// missing; with one screen there is nowhere to go.
  static func follows(_ display: DockDisplay, chosen: String?, screens: [DockScreen]) -> Bool {
    guard screens.count > 1 else { return false }
    switch display {
    case .primary: return false
    case .pointer: return true
    case .specific: return !screens.contains { $0.uuid == chosen }
    case .builtIn: return !screens.contains(where: \.isBuiltIn)
    }
  }

  /// The bands along the dock's edge of every other screen, the whole length of it.
  static func bands(edge: DockEdge, current: CGDirectDisplayID?, screens: [DockScreen]) -> [(CGDirectDisplayID, CGRect)]
  {
    screens.filter { $0.id != current }.map { screen in
      let frame = screen.frame
      let band =
        switch edge {
        case .bottom: CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: bandDepth)
        case .left: CGRect(x: frame.minX, y: frame.minY, width: bandDepth, height: frame.height)
        case .right: CGRect(x: frame.maxX - bandDepth, y: frame.minY, width: bandDepth, height: frame.height)
        }
      return (screen.id, band)
    }
  }
}

// MARK: The Mac's screens

extension DockDisplays {
  /// The screens connected now, the one with the menu bar first.
  @MainActor static var screens: [DockScreen] {
    NSScreen.screens.compactMap(screen(for:))
  }

  @MainActor static func screen(for screen: NSScreen) -> DockScreen? {
    guard let id = displayID(of: screen) else { return nil }
    return DockScreen(
      id: id, uuid: uuid(of: id) ?? String(id), name: screen.localizedName, frame: screen.frame,
      isBuiltIn: CGDisplayIsBuiltin(id) != 0)
  }

  @MainActor static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
    (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
  }

  /// The identifier that stays the same across launches and reconnections.
  static func uuid(of id: CGDirectDisplayID) -> String? {
    guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
    return CFUUIDCreateString(nil, uuid) as String?
  }
}

/// The bands at the other screens' edges while the dock follows the pointer: transparent
/// panels that only notice the pointer (tracking areas, no global monitor, DESIGN.md
/// §2.2), as the auto-hide band does.
@MainActor
final class DockScreenSwitcher {
  /// The screen whose edge the pointer stayed on, or a file was dragged to.
  var onSwitch: ((CGDirectDisplayID) -> Void)?
  private var triggers: [CGDirectDisplayID: DockEdgeTrigger] = [:]
  private var waiting: Task<Void, Never>?

  func place(_ bands: [(CGDirectDisplayID, CGRect)], overFullScreen: Bool) {
    let wanted = Set(bands.map(\.0))
    for (id, trigger) in triggers where !wanted.contains(id) {
      trigger.remove()
      triggers[id] = nil
    }
    for (id, band) in bands {
      let trigger = triggers[id] ?? makeTrigger(id)
      trigger.setOverFullScreen(overFullScreen)
      trigger.place(band)
    }
  }

  func removeAll() {
    waiting?.cancel()
    waiting = nil
    for trigger in triggers.values { trigger.remove() }
    triggers = [:]
  }

  private func makeTrigger(_ id: CGDirectDisplayID) -> DockEdgeTrigger {
    let trigger = DockEdgeTrigger()
    trigger.onHover = { [weak self] inside in self?.hovered(id, inside: inside) }
    trigger.onDragEnter = { [weak self] in self?.onSwitch?(id) }
    triggers[id] = trigger
    return trigger
  }

  private func hovered(_ id: CGDirectDisplayID, inside: Bool) {
    waiting?.cancel()
    guard inside else { return }
    waiting = Task { [weak self] in
      try? await Task.sleep(for: .seconds(DockDisplays.dwell))
      guard !Task.isCancelled else { return }
      self?.onSwitch?(id)
    }
  }
}

/// Settings → Dock: the screen the bar is on, as DockFix's "Display": the one with the
/// menu bar, following the pointer, the built-in one (on a Mac that has it), or one of
/// the screens connected now (one chosen before and not connected is listed too, so the
/// choice stays).
struct DockDisplayRow: View {
  @Binding var choice: DockDisplayChoice
  @State private var screens: [DockScreen] = []

  var body: some View {
    Picker("Display", selection: selection) {
      Text("Screen with the Menu Bar").tag(DockDisplays.primaryTag)
      Text("Follow the Pointer").tag(DockDisplays.pointerTag)
      if choice.display == .builtIn || screens.contains(where: \.isBuiltIn) {
        Text("Built-in Display Only").tag(DockDisplays.builtInTag)
      }
      ForEach(screens, id: \.uuid) { screen in
        Text(verbatim: screen.name).tag(DockDisplays.tag(forScreen: screen.uuid))
      }
      if choice.display == .specific, let uuid = choice.uuid, !screens.contains(where: { $0.uuid == uuid }) {
        Text("\(choice.name ?? "Display") (not connected)").tag(DockDisplays.tag(forScreen: uuid))
      }
    }
    .help(Text("Following the pointer, push it against the dock's edge of another screen to bring the dock there."))
    .onAppear { screens = DockDisplays.screens }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
      screens = DockDisplays.screens
    }
  }

  private var selection: Binding<String> {
    Binding {
      DockDisplays.tag(for: choice)
    } set: { tag in
      choice = DockDisplays.choice(forTag: tag, screens: screens, previous: choice)
    }
  }
}

// MARK: The picker's tags

extension DockDisplays {
  static let primaryTag = "primary"
  static let pointerTag = "pointer"
  static let builtInTag = "builtIn"
  private static let screenPrefix = "screen:"

  static func tag(forScreen uuid: String) -> String { screenPrefix + uuid }

  static func tag(for choice: DockDisplayChoice) -> String {
    switch choice.display {
    case .primary: primaryTag
    case .pointer: pointerTag
    case .builtIn: builtInTag
    case .specific: tag(forScreen: choice.uuid ?? "")
    }
  }

  /// The choice for a tag: a screen keeps its name, so it can be listed while away.
  static func choice(forTag tag: String, screens: [DockScreen], previous: DockDisplayChoice) -> DockDisplayChoice {
    if tag == pointerTag { return DockDisplayChoice(display: .pointer) }
    if tag == builtInTag { return DockDisplayChoice(display: .builtIn) }
    guard tag.hasPrefix(screenPrefix) else { return DockDisplayChoice() }
    let uuid = String(tag.dropFirst(screenPrefix.count))
    let name = screens.first { $0.uuid == uuid }?.name ?? (previous.uuid == uuid ? previous.name : nil)
    return DockDisplayChoice(display: .specific, uuid: uuid, name: name)
  }
}
