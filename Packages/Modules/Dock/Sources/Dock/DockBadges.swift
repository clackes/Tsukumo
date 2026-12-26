// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import QuartzCore

/// How a badge shows, as DockFix's: the count, or a dot alone.
enum DockBadgeStyle: String, Codable, CaseIterable, Sendable {
  case count, dot
}

/// Where a count stops, as DockFix's choices ("Apps disagree about when to stop
/// counting, and plenty never do"): above it the badge shows the cap and a plus.
enum DockBadgeCap: String, Codable, CaseIterable, Sendable {
  case nine, ninetyNine, nineHundred, unlimited

  var limit: Int? {
    switch self {
    case .nine: 9
    case .ninetyNine: 99
    case .nineHundred: 999
    case .unlimited: nil
    }
  }
}

/// Which corner of the icon the badge sits on, as DockFix's choices. Automatic is the
/// top right, or the top left on a dock at the right edge, away from the screen's edge.
enum DockBadgeCorner: String, Codable, CaseIterable, Sendable {
  case automatic, topTrailing, topLeading, bottomTrailing, bottomLeading

  func resolved(on edge: DockEdge) -> DockBadgeCorner {
    guard self == .automatic else { return self }
    return edge == .right ? .topLeading : .topTrailing
  }

  /// A badge `size` on an icon `icon` big (layer coordinates, y up): it reaches a
  /// little past the icon's sides, as Apple's does.
  func frame(of size: CGSize, on icon: CGSize, edge: DockEdge) -> CGRect {
    let corner = resolved(on: edge)
    let trailing = corner == .topTrailing || corner == .bottomTrailing
    let top = corner == .topTrailing || corner == .topLeading
    let originX = trailing ? icon.width - size.width + size.height * 0.2 : -size.height * 0.2
    let originY = top ? icon.height - size.height + size.height * 0.15 : -size.height * 0.15
    return CGRect(x: originX, y: originY, width: size.width, height: size.height)
  }
}

/// One app's own badge, chosen from its menu (DockFix's per-app "Notification Badge").
enum DockBadgeOverride: String, Codable, CaseIterable, Sendable {
  case count, dot, off
}

/// The badges' look, as the bar draws it.
struct DockBadgeLook: Equatable, Sendable {
  var style = DockBadgeStyle.count
  var cap = DockBadgeCap.ninetyNine
  /// A thin white outline, so the badge stays readable on a dark icon.
  var border = true
  /// Apps with a style of their own, by bundle identifier.
  var perApp: [String: DockBadgeStyle] = [:]
  var corner = DockBadgeCorner.automatic
  /// Size against Apple's badge (1).
  var scale = 1.0
  /// `#RRGGBB`; nil for the system's red.
  var color: String?

  static let systemRed = CGColor(srgbRed: 1, green: 0.23, blue: 0.19, alpha: 1)
  /// The colours offered beside the system's red.
  static let colors = [
    ("Orange", "#FF9F0A"), ("Green", "#32D74B"), ("Blue", "#0A84FF"), ("Purple", "#BF5AF2"),
    ("Graphite", "#8E8E93"),
  ]

  var cgColor: CGColor {
    guard let rgb = color.flatMap(DockColor.components) else { return Self.systemRed }
    return CGColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
  }

  func style(for bundleID: String?) -> DockBadgeStyle { bundleID.flatMap { perApp[$0] } ?? style }

  /// The badges to show: those of apps set to Off are left out.
  static func shown(_ badges: [String: String], overrides: [String: DockBadgeOverride]) -> [String: String] {
    badges.filter { overrides[$0.key] != .off }
  }

  /// How much a label counts, to see a badge grow: its number, 1 for a label that is not
  /// one ("!"), 0 for none.
  static func count(_ label: String?) -> Int {
    guard let label, !label.isEmpty else { return 0 }
    return Int(label.trimmingCharacters(in: .whitespaces)) ?? 1
  }

  /// The apps whose badge grew from `old` to `new` (DockFix's "bounce on increase"); a
  /// badge that appears grows from nothing.
  static func increases(from old: [String: String], to new: [String: String]) -> Set<String> {
    Set(new.keys.filter { count(new[$0]) > count(old[$0]) })
  }

  /// What a badge with Apple's `label` shows: a count over the cap becomes the cap and
  /// a plus; other labels ("!", a word) stay as they are; a dot shows no text.
  func text(_ label: String, bundleID: String? = nil) -> String {
    guard style(for: bundleID) == .count else { return "" }
    if let limit = cap.limit, let count = Int(label.trimmingCharacters(in: .whitespaces)), count > limit {
      return "\(limit)+"
    }
    return label
  }
}

/// Which open apps get a mark of their own, as DockFix's "distinguish" switches: the
/// front app a larger, fully opaque mark; an app hidden with ⌘H a ring and a faded
/// icon, grey too if chosen (DockFix's hidden icon); an app with every window
/// minimised a fainter mark, and its icon as chosen (DockFix's minimised icon).
struct DockAppMarks: Equatable, Sendable {
  var front = false
  var hidden = false
  /// A hidden app's icon: its opacity (DockFix's default, 50%) and whether it is grey.
  var hiddenIconOpacity = 0.5
  var hiddenIconGray = false
  var minimized = false
  /// A minimised app's icon (DockFix's default: as it is).
  var minimizedIconOpacity = 1.0
  var minimizedIconGray = false

  /// How much larger the front app's mark is (DockFix's default).
  static let frontScale = 1.5

  var isOn: Bool { front || hidden }

  func apply(to tile: DockTile, app: RunningApp?) -> DockTile {
    var tile = tile
    tile.isFrontmost = front && app?.isActive == true
    tile.isAppHidden = hidden && app?.isHidden == true
    tile.isAppMinimized = minimized && !tile.isAppHidden && app?.isMinimized == true
    tile.iconOpacity = tile.isAppHidden ? hiddenIconOpacity : tile.isAppMinimized ? minimizedIconOpacity : 1
    tile.iconIsGray = tile.isAppHidden ? hiddenIconGray : tile.isAppMinimized && minimizedIconGray
    return tile
  }
}

/// Follows the badges from one reading to the next to find the ones that grew. The
/// first reading only sets the starting point. An empty reading (Apple's Dock
/// restarting, badges turned off) drops it, so badges that come back do not jump.
struct BadgeWatch: Equatable, Sendable {
  private(set) var baseline: [String: String]?

  /// The apps whose badge grew since the reading before.
  mutating func read(_ badges: [String: String]) -> Set<String> {
    guard !badges.isEmpty else {
      baseline = nil
      return []
    }
    defer { baseline = badges }
    guard let baseline else { return [] }
    return DockBadgeLook.increases(from: baseline, to: badges)
  }

  /// Settings that change which badges show: the next reading starts afresh.
  mutating func reset() { baseline = nil }
}

/// DockFix's rolling digits: a badge's new count slides in, up when it grew, down when
/// it shrank; text that is not a count fades. Pure, so it is tested.
enum BadgeRoll {
  enum Direction: Equatable {
    case up, down, fade
  }

  static let duration = 0.28

  /// "99+" counts as 99; a label that is not a number gives no direction.
  static func direction(from old: String, to new: String) -> Direction {
    let number = { (text: String) in Int(text.trimmingCharacters(in: CharacterSet(charactersIn: "+"))) }
    guard let before = number(old), let after = number(new), before != after else { return .fade }
    return after > before ? .up : .down
  }

  static func transition(from old: String, to new: String) -> CATransition {
    let transition = CATransition()
    transition.duration = duration
    transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
    switch direction(from: old, to: new) {
    case .up:
      transition.type = .push
      transition.subtype = .fromBottom
    case .down:
      transition.type = .push
      transition.subtype = .fromTop
    case .fade:
      transition.type = .fade
    }
    return transition
  }
}
