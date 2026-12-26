// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation

/// The screen edge the dock sits on. The raw values are Apple's Dock `orientation`
/// values, so the hidden system Dock can follow it.
public enum DockEdge: String, Codable, CaseIterable, Sendable {
  case bottom, left, right
}

/// What a click on an app tile does (phase 3; DockFix's choices, minus window previews).
/// Show All Windows is Mission Control's App Exposé for the app (23 Dec 2026).
enum DockClickAction: String, Codable, CaseIterable, Sendable {
  case bringForward, hide, minimize, hideOthers, showAllWindows, showInFinder, quit, nothing
}

typealias DockWidgetAccent = WidgetAccent

/// What a click on a widget with more to show does: a clock or a date, Activity, Now
/// Playing. DockFix's clock offers "Show Calendar", "Open Calendar" and "None".
enum DockWidgetClick: String, Codable, CaseIterable, Sendable {
  /// The month, Activity or the player in a popover over the tile.
  case showDetail
  /// The app behind it: Calendar, Activity Monitor, the app that plays.
  case openApp
  case nothing
}

/// The dock in full-screen apps, DockFix's three choices.
enum DockFullScreen: String, Codable, CaseIterable, Sendable {
  /// Not over full-screen apps.
  case never
  /// Out of sight until the pointer reaches the edge, as Apple's Dock (the default).
  case atEdge
  /// As on any other desktop.
  case always
}

/// What the user chooses in Settings → Dock (DESIGN.md §2.2.3, phase 1). Ranges and
/// defaults are DockFix's, measured on 21 Dec 2026 (Docs/RESEARCH-NOTCHNOOK-DOCKFIX.md).
struct DockSettings: Codable, Equatable, Sendable {
  static let iconSizeRange: ClosedRange<Double> = 28...96
  static let amountRange: ClosedRange<Double> = 1.0...2.2
  static let reachRange: ClosedRange<Double> = 1...4
  static let distanceRange: ClosedRange<Double> = 0...40
  static let widgetOpacityRange: ClosedRange<Double> = 0...0.6
  /// DockFix's auto-hide delays: reveal none…1 s, hide none…3 s (none by default).
  static let revealDelayRange: ClosedRange<Double> = 0...1
  static let hideDelayRange: ClosedRange<Double> = 0...3
  /// DockFix's reveal and hide speeds: 0.25× to instant (the top of the range), 1× by default.
  static let speedRange: ClosedRange<Double> = 0.25...4
  /// DockFix's item spacing and content padding, in points (6 and 10 by default in both).
  static let spacingRange: ClosedRange<Double> = 0...20
  static let paddingRange: ClosedRange<Double> = 4...20
  /// How long the pointer rests on an app before its windows' previews show.
  static let previewDelayRange: ClosedRange<Double> = 0...2
  /// DockFix's reveal sensitivity: how deep the band at the edge is, in points.
  static let sensitivityRange: ClosedRange<Double> = 1...20

  var edge = DockEdge.bottom
  var iconSize = 52.0
  var magnifies = true
  /// Scale of the tile under the pointer.
  var amount = 1.35
  /// How far the magnification reaches on each side, in icons.
  var reach = 2.0
  /// Gap between the bar and the screen edge.
  var distance = 8.0
  /// Where the bar sits along its edge, DockFix's axis position: 0 at the start (left,
  /// or top on a side edge), 0.5 in the middle, 1 at the end.
  var position = 0.5
  /// When the bar is longer than the edge: smaller icons, or what does not fit left out.
  var overflow = DockOverflow.scaleToFit
  /// Room between tiles, and between the tiles and the bar's ends and sides.
  var spacing = 6.0
  var padding = 10.0
  var showsTitles = true
  var titleSize = DockTitleSize.medium
  var bounces = true
  /// The bar slides off the screen while the pointer is elsewhere and comes back when
  /// it reaches the edge, as Apple's and DockFix's docks can (off by default in both).
  var autoHides = false
  /// Extra wait, in seconds, before the bar comes back and before it goes.
  var revealDelay = 0.0
  var hideDelay = 0.0
  var revealSpeed = 1.0
  var hideSpeed = 1.0
  /// How close to the edge the pointer must get to bring the bar back: 3 pt, as macOS
  /// and DockFix by default; wider is easier to summon by accident.
  var revealSensitivity = 3.0
  var fullScreen = DockFullScreen.atEdge
  /// Apps with their own choice in full screen (DockFullScreenApps.swift), by bundle id.
  var fullScreenRules: [String: DockFullScreen] = [:]
  /// Apps that never get a tile, even while they run (DockFix's Hidden Apps).
  var hiddenApps: [String] = []
  var hidesSystemDock = true
  /// Stretches the hidden Dock's arrival to a minute while a full-screen app is in front.
  var hidesInFullScreen = false
  /// The edge Apple's hidden Dock waits at (DockFix's "Position of Apple's Dock"); nil
  /// follows the bar's edge, as before.
  var systemDockEdge: DockEdge?
  /// The screen the bar is on (DockFix's "Display"): the one with the menu bar by default.
  var screen = DockDisplayChoice()
  /// Opacity of the white behind each widget (DockFix's default: 20%).
  var widgetOpacity = 0.2
  var widgetAccent = DockWidgetAccent.own
  var widgetClick = DockWidgetClick.showDetail
  /// Now Playing shows sound levels in place of the progress (DockFix's "levels").
  var nowPlayingLevels = false
  /// Now Playing on the widgets' background, not its cover's colours (DockFix's "Glass").
  var nowPlayingGlass = false
  /// The app Now Playing opens while nothing plays (DockFix's "preferred music app").
  var musicApp = MusicApp.automatic
  /// DockFix's clock options for the clock widgets in the bar.
  var clockStyle = DockClockStyle()
  /// Now Playing's long titles slide (DockFix's "scroll", on there); its progress line shows.
  var nowPlayingScrolls = true
  var nowPlayingProgress = true
  /// DockFix's floating player: its shape and whether it is open.
  var floatingPlayer = DockFloatingPlayerSettings()
  /// DockFix's menu bar player: the song in the menu bar, the player under it.
  var menuBarPlayer = DockMenuBarPlayerSettings()
  /// Activity Monitor's tile: its own icon (as before) or a live reading.
  var activityIcon = DockActivityIcon.appIcon
  /// A click on the app already in front.
  var frontAppClick = DockClickAction.bringForward
  var optionClick = DockClickAction.hide
  var commandClick = DockClickAction.showInFinder
  var shiftClick = DockClickAction.bringForward
  /// The app's windows at the top of its menu: older saves' choice, read into `appMenu`.
  var showsWindowsInMenu = true
  /// The groups of an app's menu, their order and the ones turned off (DockAppMenu.swift).
  var appMenu = DockAppMenuLayout()
  /// Bringing an app forward brings all its windows, as Apple's Dock (DockFix's "Bring
  /// all windows forward", on by default); off, only its main and key windows.
  var bringsAllWindows = true
  /// Scrolling up on a running app's icon shows its windows in App Exposé (DockFix's
  /// "Scroll up to reveal windows", off by default).
  var scrollShowsWindows = false
  /// Open disk images beside the Trash (DockFix's "Show open disk images", off by default).
  var showsDiskImages = false
  /// How each folder in the dock lists its files, by path.
  var folderSorts: [String: DockFolderSort] = [:]
  /// How each folder opens, by path: a grid when missing.
  var folderStyles: [String: DockFolderStyle] = [:]
  /// The browser each website opens in, by address (DockFix's website "browser"): a
  /// bundle identifier; the default browser when missing.
  var linkBrowsers: [String: String] = [:]
  /// Apps' badges, read from Apple's hidden Dock (phase 4, needs Accessibility).
  var showsBadges = true
  /// The badges' look, as DockFix's: count or dot, where the count stops, the outline.
  var badgeStyle = DockBadgeStyle.count
  var badgeCap = DockBadgeCap.ninetyNine
  var badgeBorder = true
  /// An app's icon jumps once when its badge grows (DockFix's default).
  var badgeBounces = true
  /// The badge's corner, size and colour (nil: the system's red), as DockFix's.
  var badgeCorner = DockBadgeCorner.automatic
  var badgeScale = 1.0
  var badgeColor: String?
  static let badgeScaleRange: ClosedRange<Double> = 0.6...1.6
  /// Apps whose badge differs from the rest, chosen from their menu.
  var badgeOverrides: [String: DockBadgeOverride] = [:]
  /// DockFix's "distinguish frontmost" and "distinguish hidden" (off by default in both).
  var marksFrontApp = false
  var marksHiddenApps = false
  /// A hidden app's icon while hidden apps are marked: opacity and grey (DockFix's
  /// hidden icon: 50%, in colour).
  var hiddenIconOpacity = 0.5
  var hiddenIconGray = false
  static let iconOpacityRange: ClosedRange<Double> = 0.1...1
  /// DockFix's "distinguish minimized" (off by default): apps with every window
  /// minimised get a fainter mark, and their icon as chosen (as it is by default).
  var marksMinimizedApps = false
  var minimizedIconOpacity = 1.0
  var minimizedIconGray = false
  /// Minimised windows beside the Trash, as in Apple's Dock (phase 4, needs Accessibility).
  var showsMinimizedWindows = true
  /// The bar's look: material, tint, opacity, corners, border, icon shape (phase 5).
  var look = DockLook()
  /// Apps' icons chosen by the user: bundle id to the copy kept in Tsukumo's folder.
  var customIcons: [String: String] = [:]
  /// Pictures of an app's windows while the pointer rests on it (phase 5, needs Screen
  /// Recording). Off until the user turns it on: even with the permission granted, macOS
  /// asks from time to time to confirm it at the first capture, and a hover alone should
  /// not bring up a system prompt.
  var showsPreviews = false
  /// DockFix's preview delay is 0.4 s; Tsukumo's has been 0.6 s.
  var previewDelay = 0.6
  /// The buttons on a window's preview, all three by default, as in DockFix.
  var previewControls = DockWindowAction.allCases

  init() {}

  /// Keys missing in older saves keep their default; values out of range are clamped.
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let defaults = DockSettings()
    edge = try container.decodeIfPresent(DockEdge.self, forKey: .edge) ?? defaults.edge
    iconSize = try container.decodeIfPresent(Double.self, forKey: .iconSize) ?? defaults.iconSize
    magnifies = try container.decodeIfPresent(Bool.self, forKey: .magnifies) ?? defaults.magnifies
    amount = try container.decodeIfPresent(Double.self, forKey: .amount) ?? defaults.amount
    reach = try container.decodeIfPresent(Double.self, forKey: .reach) ?? defaults.reach
    distance = try container.decodeIfPresent(Double.self, forKey: .distance) ?? defaults.distance
    position = try container.decodeIfPresent(Double.self, forKey: .position) ?? defaults.position
    spacing = try container.decodeIfPresent(Double.self, forKey: .spacing) ?? defaults.spacing
    padding = try container.decodeIfPresent(Double.self, forKey: .padding) ?? defaults.padding
    showsTitles = try container.decodeIfPresent(Bool.self, forKey: .showsTitles) ?? defaults.showsTitles
    titleSize = (try? container.decodeIfPresent(DockTitleSize.self, forKey: .titleSize)) ?? defaults.titleSize
    bounces = try container.decodeIfPresent(Bool.self, forKey: .bounces) ?? defaults.bounces
    autoHides = try container.decodeIfPresent(Bool.self, forKey: .autoHides) ?? defaults.autoHides
    revealDelay = try container.decodeIfPresent(Double.self, forKey: .revealDelay) ?? defaults.revealDelay
    hideDelay = try container.decodeIfPresent(Double.self, forKey: .hideDelay) ?? defaults.hideDelay
    revealSpeed = try container.decodeIfPresent(Double.self, forKey: .revealSpeed) ?? defaults.revealSpeed
    hideSpeed = try container.decodeIfPresent(Double.self, forKey: .hideSpeed) ?? defaults.hideSpeed
    revealSensitivity =
      try container.decodeIfPresent(Double.self, forKey: .revealSensitivity) ?? defaults.revealSensitivity
    fullScreen = (try? container.decodeIfPresent(DockFullScreen.self, forKey: .fullScreen)) ?? defaults.fullScreen
    hiddenApps = (try? container.decodeIfPresent([String].self, forKey: .hiddenApps)) ?? []
    hidesSystemDock = try container.decodeIfPresent(Bool.self, forKey: .hidesSystemDock) ?? defaults.hidesSystemDock
    hidesInFullScreen =
      try container.decodeIfPresent(Bool.self, forKey: .hidesInFullScreen) ?? defaults.hidesInFullScreen
    widgetOpacity = try container.decodeIfPresent(Double.self, forKey: .widgetOpacity) ?? defaults.widgetOpacity
    widgetAccent =
      (try? container.decodeIfPresent(DockWidgetAccent.self, forKey: .widgetAccent)) ?? defaults.widgetAccent
    widgetClick = (try? container.decodeIfPresent(DockWidgetClick.self, forKey: .widgetClick)) ?? defaults.widgetClick
    frontAppClick = Self.action(container, .frontAppClick) ?? defaults.frontAppClick
    optionClick = Self.action(container, .optionClick) ?? defaults.optionClick
    commandClick = Self.action(container, .commandClick) ?? defaults.commandClick
    shiftClick = Self.action(container, .shiftClick) ?? defaults.shiftClick
    showsWindowsInMenu =
      try container.decodeIfPresent(Bool.self, forKey: .showsWindowsInMenu) ?? defaults.showsWindowsInMenu
    folderSorts = (try? container.decodeIfPresent([String: DockFolderSort].self, forKey: .folderSorts)) ?? [:]
    showsBadges = try container.decodeIfPresent(Bool.self, forKey: .showsBadges) ?? defaults.showsBadges
    try decodeAdditions(from: decoder)
    showsMinimizedWindows =
      try container.decodeIfPresent(Bool.self, forKey: .showsMinimizedWindows) ?? defaults.showsMinimizedWindows
    look = (try? container.decodeIfPresent(DockLook.self, forKey: .look)) ?? defaults.look
    customIcons = (try? container.decodeIfPresent([String: String].self, forKey: .customIcons)) ?? [:]
    showsPreviews = try container.decodeIfPresent(Bool.self, forKey: .showsPreviews) ?? defaults.showsPreviews
    previewDelay = try container.decodeIfPresent(Double.self, forKey: .previewDelay) ?? defaults.previewDelay
    self = clamped
  }

  /// Settings added on 23 Dec 2026 (the badges' look, the open apps' marks, clicks),
  /// apart so the decoder stays short. Missing keys keep their defaults.
  private mutating func decodeAdditions(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    bringsAllWindows = try container.decodeIfPresent(Bool.self, forKey: .bringsAllWindows) ?? bringsAllWindows
    scrollShowsWindows = try container.decodeIfPresent(Bool.self, forKey: .scrollShowsWindows) ?? scrollShowsWindows
    showsDiskImages = try container.decodeIfPresent(Bool.self, forKey: .showsDiskImages) ?? showsDiskImages
    folderStyles = (try? container.decodeIfPresent([String: DockFolderStyle].self, forKey: .folderStyles)) ?? [:]
    linkBrowsers = (try? container.decodeIfPresent([String: String].self, forKey: .linkBrowsers)) ?? [:]
    nowPlayingLevels = try container.decodeIfPresent(Bool.self, forKey: .nowPlayingLevels) ?? nowPlayingLevels
    nowPlayingGlass = try container.decodeIfPresent(Bool.self, forKey: .nowPlayingGlass) ?? nowPlayingGlass
    musicApp = (try? container.decodeIfPresent(MusicApp.self, forKey: .musicApp)) ?? musicApp
    clockStyle = (try? container.decodeIfPresent(DockClockStyle.self, forKey: .clockStyle)) ?? clockStyle
    nowPlayingScrolls = try container.decodeIfPresent(Bool.self, forKey: .nowPlayingScrolls) ?? nowPlayingScrolls
    nowPlayingProgress = try container.decodeIfPresent(Bool.self, forKey: .nowPlayingProgress) ?? nowPlayingProgress
    activityIcon = (try? container.decodeIfPresent(DockActivityIcon.self, forKey: .activityIcon)) ?? activityIcon
    floatingPlayer =
      (try? container.decodeIfPresent(DockFloatingPlayerSettings.self, forKey: .floatingPlayer)) ?? floatingPlayer
    menuBarPlayer =
      (try? container.decodeIfPresent(DockMenuBarPlayerSettings.self, forKey: .menuBarPlayer)) ?? menuBarPlayer
    badgeStyle = (try? container.decodeIfPresent(DockBadgeStyle.self, forKey: .badgeStyle)) ?? badgeStyle
    badgeCap = (try? container.decodeIfPresent(DockBadgeCap.self, forKey: .badgeCap)) ?? badgeCap
    badgeBorder = try container.decodeIfPresent(Bool.self, forKey: .badgeBorder) ?? badgeBorder
    badgeBounces = try container.decodeIfPresent(Bool.self, forKey: .badgeBounces) ?? badgeBounces
    marksFrontApp = try container.decodeIfPresent(Bool.self, forKey: .marksFrontApp) ?? marksFrontApp
    marksHiddenApps = try container.decodeIfPresent(Bool.self, forKey: .marksHiddenApps) ?? marksHiddenApps
    hiddenIconOpacity = try container.decodeIfPresent(Double.self, forKey: .hiddenIconOpacity) ?? hiddenIconOpacity
    hiddenIconGray = try container.decodeIfPresent(Bool.self, forKey: .hiddenIconGray) ?? hiddenIconGray
    marksMinimizedApps = try container.decodeIfPresent(Bool.self, forKey: .marksMinimizedApps) ?? marksMinimizedApps
    minimizedIconOpacity =
      try container.decodeIfPresent(Double.self, forKey: .minimizedIconOpacity) ?? minimizedIconOpacity
    minimizedIconGray = try container.decodeIfPresent(Bool.self, forKey: .minimizedIconGray) ?? minimizedIconGray
    badgeOverrides =
      (try? container.decodeIfPresent([String: DockBadgeOverride].self, forKey: .badgeOverrides)) ?? badgeOverrides
    badgeCorner = (try? container.decodeIfPresent(DockBadgeCorner.self, forKey: .badgeCorner)) ?? badgeCorner
    badgeScale = try container.decodeIfPresent(Double.self, forKey: .badgeScale) ?? badgeScale
    badgeColor = (try? container.decodeIfPresent(String.self, forKey: .badgeColor)).flatMap(DockColor.normalized)
    overflow = (try? container.decodeIfPresent(DockOverflow.self, forKey: .overflow)) ?? overflow
    systemDockEdge = try? container.decodeIfPresent(DockEdge.self, forKey: .systemDockEdge)
    screen = (try? container.decodeIfPresent(DockDisplayChoice.self, forKey: .screen)) ?? screen
    if let names = try? container.decodeIfPresent([String].self, forKey: .previewControls) {
      previewControls = DockWindowAction.listed(names)
    }
    fullScreenRules = (try? container.decodeIfPresent([String: DockFullScreen].self, forKey: .fullScreenRules)) ?? [:]
    if let layout = try? container.decodeIfPresent(DockAppMenuLayout.self, forKey: .appMenu) {
      appMenu = layout
    } else if !showsWindowsInMenu {
      appMenu.set(.windows, on: false)
    }
  }

  /// A saved click action; an unknown one (from a newer version) reads as missing.
  private static func action<Key: CodingKey>(_ container: KeyedDecodingContainer<Key>, _ key: Key) -> DockClickAction? {
    try? container.decodeIfPresent(DockClickAction.self, forKey: key)
  }

  /// The same settings with every number inside its range.
  var badges: DockBadgeLook {
    DockBadgeLook(
      style: badgeStyle, cap: badgeCap, border: badgeBorder,
      perApp: badgeOverrides.compactMapValues { $0 == .off ? nil : DockBadgeStyle(rawValue: $0.rawValue) },
      corner: badgeCorner, scale: badgeScale, color: badgeColor)
  }
  var marks: DockAppMarks {
    DockAppMarks(
      front: marksFrontApp, hidden: marksHiddenApps, hiddenIconOpacity: hiddenIconOpacity,
      hiddenIconGray: hiddenIconGray, minimized: marksMinimizedApps, minimizedIconOpacity: minimizedIconOpacity,
      minimizedIconGray: minimizedIconGray)
  }

  var clamped: DockSettings {
    var copy = self
    copy.iconSize = iconSize.clamped(to: Self.iconSizeRange)
    copy.amount = amount.clamped(to: Self.amountRange)
    copy.reach = reach.clamped(to: Self.reachRange)
    copy.distance = distance.clamped(to: Self.distanceRange)
    copy.position = position.clamped(to: 0...1)
    copy.spacing = spacing.clamped(to: Self.spacingRange)
    copy.padding = padding.clamped(to: Self.paddingRange)
    copy.previewDelay = previewDelay.clamped(to: Self.previewDelayRange)
    copy.badgeScale = badgeScale.clamped(to: Self.badgeScaleRange)
    copy.hiddenIconOpacity = hiddenIconOpacity.clamped(to: Self.iconOpacityRange)
    copy.minimizedIconOpacity = minimizedIconOpacity.clamped(to: Self.iconOpacityRange)
    copy.revealDelay = revealDelay.clamped(to: Self.revealDelayRange)
    copy.hideDelay = hideDelay.clamped(to: Self.hideDelayRange)
    copy.revealSpeed = revealSpeed.clamped(to: Self.speedRange)
    copy.hideSpeed = hideSpeed.clamped(to: Self.speedRange)
    copy.revealSensitivity = revealSensitivity.clamped(to: Self.sensitivityRange)
    copy.widgetOpacity = widgetOpacity.clamped(to: Self.widgetOpacityRange)
    copy.look = look.clamped
    return copy
  }

  /// The geometry the bar is laid out with. `icon` may be smaller than `iconSize` when
  /// the dock would not fit on the screen (scale to fit, DockFix's default).
  func metrics(icon: Double? = nil) -> DockMetrics {
    DockMetrics(
      icon: icon ?? iconSize, spacing: spacing, padding: padding, dividerWidth: 12,
      amount: magnifies ? amount : 1, reach: reach)
  }
}

extension Double {
  func clamped(to range: ClosedRange<Double>) -> Double {
    min(max(self, range.lowerBound), range.upperBound)
  }
}

extension DockSettings {
  /// Apple's Dock `orientation` for the hidden Dock: the chosen edge or the bar's.
  var systemDockOrientation: String { (systemDockEdge ?? edge).rawValue }
}

extension DockSettings {
  /// The part of the settings every surface with widgets shares (`SharedWidgetLook`). The
  /// dock keeps its own copy, so profiles and files hold it as before.
  var widgetLook: WidgetLook {
    get {
      var shared = WidgetLook()
      shared.background = widgetOpacity
      shared.accent = widgetAccent
      shared.corners = look.tileCorners
      shared.clock = clockStyle
      shared.nowPlayingGlass = nowPlayingGlass
      shared.musicApp = musicApp
      return shared
    }
    set {
      widgetOpacity = newValue.background
      widgetAccent = newValue.accent
      look.tileCorners = newValue.corners
      clockStyle = newValue.clock
      nowPlayingGlass = newValue.nowPlayingGlass
      musicApp = newValue.musicApp
    }
  }
}
