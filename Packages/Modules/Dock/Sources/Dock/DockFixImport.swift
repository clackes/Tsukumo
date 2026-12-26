// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation

/// "Use DockFix's Dock" (Settings → Dock): DockFix's items and the settings that have a
/// match here, read from its `dock.json`, the only file of DockFix's that Tsukumo opens
/// (never its licence or account files). Kinds Tsukumo has no match for are skipped.
/// Finder comes first and the Trash last, as in every Tsukumo dock.
enum DockFixImport {
  static var fileURL: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Application Support/DockFix/dock.json")
  }

  static var isAvailable: Bool { FileManager.default.isReadableFile(atPath: fileURL.path) }

  struct Result: Equatable {
    var items: [DockItem]
    var settings: DockSettings
    /// Items of kinds Tsukumo has no match for.
    var skipped: Int
  }

  /// DockFix's widgets and the catalog's widget each one becomes, with its width.
  static let widgets: [String: (id: String, columns: Int)] = [
    "clock": ("islands.clock", 2), "nowPlaying": ("island.media", 2),
  ]

  /// DockFix's materials, icon shapes and indicator styles, as the closest Tsukumo has:
  /// Faded Glass is the clearer glass, Color the solid bar, Classic 3D the
  /// shelf; squircle and rounded icons are the apps' own shape; the corner mark is a dot.
  /// DockFix's settings call its "plate" mark Card. Its Image mark comes without the
  /// picture, a file of DockFix's that Tsukumo does not open.
  static let materials: [String: DockBarStyle] = [
    "liquidGlass": .glass, "fadedGlass": .clear, "color": .solid, "classic3D": .shelf,
  ]
  static let iconShapes: [String: DockIconShape] = ["squircle": .system, "rounded": .system, "circle": .circle]
  static let indicators: [String: DockIndicator] = [
    "dot": .dot, "ring": .ring, "bar": .bar, "plate": .card, "image": .image, "corner": .dot, "none": .none,
  ]

  static func read(_ data: Data, over settings: DockSettings) -> Result? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let entries = root["items"] as? [[String: Any]]
    else { return nil }
    var items: [DockItem] = []
    var skipped = 0
    for entry in entries {
      guard let item = item(entry) else {
        skipped += 1
        continue
      }
      // Dividers may repeat; an app or a widget is there once.
      if item != .divider, items.contains(item) { continue }
      items.append(item)
    }
    items.removeAll { $0 == .app(DockItems.finder) || $0 == .trash }
    let imported = DockItems.normalized([.app(DockItems.finder)] + items + [.trash])
    var new = settings
    apply(theme: root["theme"] as? [String: Any] ?? [:], behavior: root["behavior"] as? [String: Any] ?? [:], to: &new)
    if let player = entries.first(where: { $0["kind"] as? String == "nowPlaying" })?["config"] as? [String: Any] {
      nowPlaying(player, into: &new)
    }
    importBrowsers(entries, into: &new)
    if let clock = entries.first(where: { $0["kind"] as? String == "clock" })?["config"] as? [String: Any] {
      new.clockStyle = clockStyle(clock)
    }
    let behavior = root["behavior"] as? [String: Any] ?? [:]
    if let overflow = (behavior["overflow"] as? String).flatMap(DockOverflow.init(rawValue:)) {
      new.overflow = overflow
    }
    // Its order of an app's menu; empty for its default.
    if let order = (behavior["appMenuSectionOrder"] as? [String]).flatMap(DockAppMenuLayout.init(dockFixOrder:)) {
      new.appMenu = order
    }
    applyLater(behavior: behavior, to: &new)
    if let rules = behavior["fullScreenAppRules"] as? [String: String] {
      new.fullScreenRules = rules.compactMapValues { DockSettings.dockFixPresences[$0] }
    }
    return Result(items: imported, settings: new.clamped, skipped: skipped)
  }

  /// DockFix keeps its widgets' options as text: Now Playing's "levels" in place of the
  /// progress, its "progress" line and its "scroll" of long titles.
  static func nowPlaying(_ config: [String: Any], into settings: inout DockSettings) {
    if let levels = config["levels"] as? String { settings.nowPlayingLevels = levels == "true" }
    if let progress = config["progress"] as? String { settings.nowPlayingProgress = progress == "true" }
    if let scroll = config["scroll"] as? String { settings.nowPlayingScrolls = scroll == "true" }
  }

  /// DockFix keeps its clock's options as text: "true"/"false", a face, a size. Its Word
  /// and World faces have no match in the bar's clock and read as Digital.
  static func clockStyle(_ config: [String: Any]) -> DockClockStyle {
    var style = DockClockStyle()
    let flag = { (key: String) in (config[key] as? String) == "true" || (config[key] as? Bool) == true }
    style.face =
      ((config["face"] ?? config["style"]) as? String).flatMap(DockClockStyle.Face.init(rawValue:)) ?? .digital
    style.seconds = flag("seconds")
    style.blinkColon = flag("blinkColon")
    style.leadingZero = flag("leadingZero")
    style.textSize = (config["textSize"] as? String).flatMap(DockClockStyle.TextSize.init(rawValue:)) ?? .medium
    style.dateStyle =
      (config["dateStyle"] as? String).flatMap(DockClockStyle.DateStyle.init(rawValue:)) ?? .weekdayDay
    return style
  }

  /// Behaviour options brought later (24 Dec 2026), apart so `read` stays short.
  private static func applyLater(behavior: [String: Any], to new: inout DockSettings) {
    // "albumColors" (the default) or a glass one.
    if let style = behavior["nowPlayingStyle"] as? String { new.nowPlayingGlass = style.lowercased().contains("glass") }
    if let app = (behavior["preferredMusicApp"] as? String).flatMap(MusicApp.init(rawValue:)) { new.musicApp = app }
    if let controls = behavior["windowPreviewControls"] as? [String] {
      new.previewControls = DockWindowAction.listed(controls)
    }
    // DockFix's choice of screen; a screen it chose is not named in its file.
    switch behavior["displayMode"] as? String {
    case "pointer": new.screen = DockDisplayChoice(display: .pointer)
    case "primary", "main": new.screen = DockDisplayChoice(display: .primary)
    default: break
    }
    if let shown = behavior["menuBarPlayer"] as? Bool { new.menuBarPlayer.isOn = shown }
    if let size = (behavior["menuBarPlayerSize"] as? String).flatMap(DockMenuBarPlayerSize.init(rawValue:)) {
      new.menuBarPlayer.size = size
    }
    // Its shape only: whether it is open stays as it is.
    if let layout = (behavior["floatingPlayerLayout"] as? String).flatMap(NowPlayingFloatingLayout.init(rawValue:)) {
      new.floatingPlayer.layout = layout
    }
  }

  private static func item(_ entry: [String: Any]) -> DockItem? {
    let config = entry["config"] as? [String: Any] ?? [:]
    switch entry["kind"] as? String {
    case "app": return (config["bundleID"] as? String).map(DockItem.app)
    case "divider": return .divider
    case "runningApps": return .runningApps
    case "trash": return .trash
    case "spacer":
      let width = (config["width"] as? String).flatMap(Double.init) ?? (config["width"] as? Double)
      return .newSpacer(width: width ?? DockItem.newSpacerWidth)
    case "folder", "file":
      let path = (config["path"] as? String) ?? (config["url"] as? String).flatMap { URL(string: $0)?.path }
      return path.map { entry["kind"] as? String == "file" ? .file(path: $0) : .folder(path: $0) }
    case "website":
      return link(config)
    case "appFolder":
      return DockAppFolder.item(fromDockFix: config)
    case let kind?:
      return widgets[kind].map { .widget(id: $0.id, columns: $0.columns) }
    case nil:
      return nil
    }
  }

  /// The browser each of DockFix's websites opens in, when it names one.
  private static func importBrowsers(_ entries: [[String: Any]], into settings: inout DockSettings) {
    for entry in entries where entry["kind"] as? String == "website" {
      let config = entry["config"] as? [String: Any] ?? [:]
      guard case .link(let url, _) = link(config), let browser = DockLink.browser(fromDockFix: config["browser"])
      else { continue }
      settings.linkBrowsers[url] = browser
    }
  }

  /// DockFix's website: its address and label. The favicon it may show is not
  /// fetched; the tile gets Tsukumo's monogram.
  private static func link(_ config: [String: Any]) -> DockItem? {
    guard let text = (config["url"] as? String) ?? (config["address"] as? String), let url = DockLink.webURL(text)
    else { return nil }
    let label = ((config["label"] as? String) ?? (config["title"] as? String) ?? "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return .link(url: url.absoluteString, title: label.isEmpty ? DockLink.host(of: text) : label)
  }

  private static func apply(theme: [String: Any], behavior: [String: Any], to settings: inout DockSettings) {
    if let edge = (theme["edge"] as? String).flatMap(DockEdge.init(rawValue:)) { settings.edge = edge }
    if let size = (theme["labelSize"] as? String).flatMap(DockTitleSize.init(rawValue:)) { settings.titleSize = size }
    copy(
      theme,
      [
        ("iconSize", \.iconSize), ("magnification", \.amount), ("magnificationInfluence", \.reach),
        ("screenMargin", \.distance), ("axisPosition", \.position), ("itemSpacing", \.spacing),
        ("contentPadding", \.padding),
      ], to: &settings)
    copy(
      theme,
      [
        ("magnificationEnabled", \.magnifies), ("showLabels", \.showsTitles),
        ("distinguishFrontmost", \.marksFrontApp), ("distinguishHidden", \.marksHiddenApps),
        ("distinguishMinimized", \.marksMinimizedApps),
      ], to: &settings)
    copy(
      behavior,
      [
        ("revealDelay", \.revealDelay), ("hideDelay", \.hideDelay), ("revealSpeed", \.revealSpeed),
        ("hideSpeed", \.hideSpeed), ("hotEdgeThickness", \.revealSensitivity),
        ("windowPreviewDelay", \.previewDelay),
      ], to: &settings)
    copy(behavior, [("launchBounce", \.bounces), ("autoHide", \.autoHides)], to: &settings)
    copy(behavior, [("showsDiskImages", \.showsDiskImages)], to: &settings)
    copy(
      behavior, [("bringAllWindowsForward", \.bringsAllWindows), ("scrollToRevealWindows", \.scrollShowsWindows)],
      to: &settings)
    copy(behavior, [("hiddenAppBundleIDs", \.hiddenApps)], to: &settings)
    let presences: [String: DockFullScreen] = ["onReveal": .atEdge, "never": .never, "always": .always]
    if let presence = (behavior["fullScreenPresence"] as? String).flatMap({ presences[$0] }) {
      settings.fullScreen = presence
    }
    let clicks: [(String, WritableKeyPath<DockSettings, DockClickAction>)] = [
      ("frontmostClick", \.frontAppClick), ("optionClick", \.optionClick), ("commandClick", \.commandClick),
      ("shiftClick", \.shiftClick),
    ]
    for (key, path) in clicks {
      if let action = clickAction(behavior[key]) { settings[keyPath: path] = action }
    }
    settings.look = look(theme, over: settings.look)
    badges(theme["badge"] as? [String: Any] ?? [:], to: &settings)
    let hiddenIcon = theme["hiddenIcon"] as? [String: Any] ?? [:]
    copy(hiddenIcon, [("opacity", \.hiddenIconOpacity)], to: &settings)
    copy(hiddenIcon, [("grayscale", \.hiddenIconGray)], to: &settings)
    let minimizedIcon = theme["minimizedIcon"] as? [String: Any] ?? [:]
    copy(minimizedIcon, [("opacity", \.minimizedIconOpacity)], to: &settings)
    copy(minimizedIcon, [("grayscale", \.minimizedIconGray)], to: &settings)
    if let opacity = theme["widgetBackgroundOpacity"] as? Double { settings.widgetOpacity = opacity }
    if theme["showWidgetBackgrounds"] as? Bool == false { settings.widgetOpacity = 0 }
  }

  /// DockFix's badge: off, a count or a dot; where the count stops; the outline.
  private static func badges(_ badge: [String: Any], to settings: inout DockSettings) {
    switch badge["style"] as? String {
    case "off": settings.showsBadges = false
    case let style?:
      if let style = DockBadgeStyle(rawValue: style) {
        settings.showsBadges = true
        settings.badgeStyle = style
      }
    case nil: break
    }
    if let cap = (badge["cap"] as? String).flatMap(DockBadgeCap.init(rawValue:)) { settings.badgeCap = cap }
    if let border = badge["border"] as? Bool { settings.badgeBorder = border }
    if let bounces = badge["bounceOnIncrease"] as? Bool { settings.badgeBounces = bounces }
    if let corner = (badge["corner"] as? String).flatMap(DockBadgeCorner.init(rawValue:)) {
      settings.badgeCorner = corner
    }
    if let scale = badge["scale"] as? Double { settings.badgeScale = scale }
    // DockFix's own colour only for "custom"; the system's and the app's accent stay red.
    if let tint = badge["tint"] as? String {
      settings.badgeColor = tint == "custom" ? (badge["color"] as? String).flatMap(DockColor.normalized) : nil
    }
  }

  /// The bar's look: material, tint, opacity, corners, border, icon shape and the open
  /// apps' mark with its colour, opacity and size. A tint (or a mark's colour) that is
  /// not `#RRGGBB` (or none, DockFix's "") leaves it automatic; DockFix's two-tone bar
  /// brings its second colour.
  private static func look(_ theme: [String: Any], over look: DockLook) -> DockLook {
    var new = look
    if let style = (theme["dockMaterial"] as? String).flatMap({ materials[$0] }) { new.style = style }
    if let tint = theme["dockTint"] as? String { new.tint = DockColor.normalized(tint) }
    if let twoTone = theme["dockTwoTone"] as? Bool {
      new.tintEnd = twoTone ? (theme["dockTintEnd"] as? String).flatMap(DockColor.normalized) : nil
    }
    if let opacity = theme["dockOpacity"] as? Double { new.opacity = opacity }
    if let corners = theme["backgroundCornerRadius"] as? Double { new.corners = corners }
    if let border = theme["dockBorder"] as? Bool { new.border = border }
    if let shape = (theme["iconShape"] as? String).flatMap({ iconShapes[$0] }) { new.iconShape = shape }
    if let mark = theme["indicator"] as? [String: Any] { new = self.mark(mark, over: new) }
    return more(theme, over: new).clamped
  }

  /// The full-width bar, the tiles' corners and the front, hidden and minimised apps' marks.
  private static func more(_ theme: [String: Any], over look: DockLook) -> DockLook {
    var new = look
    if let fullWidth = theme["fullWidth"] as? Bool { new.fullWidth = fullWidth }
    if let corners = theme["tileCornerRadius"] as? Double { new.tileCorners = corners }
    if let alignment = (theme["fullWidthAlignment"] as? String).flatMap(DockAlignment.init(dockFix:)) {
      new.alignment = alignment
    }
    let states: [(String, WritableKeyPath<DockLook, DockStateMark>)] = [
      ("frontmostIndicator", \.frontMark), ("hiddenIndicator", \.hiddenMark), ("minimizedIndicator", \.minimizedMark),
    ]
    for (key, path) in states {
      if let mark = theme[key] as? [String: Any] { new[keyPath: path] = stateMark(mark) }
    }
    return new
  }

  /// The open apps' mark: its style, colour (DockFix's "" is the automatic one),
  /// opacity and size.
  private static func mark(_ indicator: [String: Any], over look: DockLook) -> DockLook {
    var new = look
    if let style = (indicator["style"] as? String).flatMap({ indicators[$0] }) { new.indicator = style }
    if let color = indicator["color"] as? String { new.markColor = DockColor.normalized(color) }
    if let opacity = indicator["opacity"] as? Double { new.markOpacity = opacity }
    if let scale = indicator["scale"] as? Double { new.markSize = scale }
    return new
  }

  /// DockFix's front, hidden or minimised apps' indicator: every part set (its "" colour
  /// is the automatic one).
  private static func stateMark(_ indicator: [String: Any]) -> DockStateMark {
    DockStateMark(
      style: (indicator["style"] as? String).flatMap { indicators[$0] },
      color: (indicator["color"] as? String).flatMap(DockColor.normalized),
      opacity: indicator["opacity"] as? Double, scale: indicator["scale"] as? Double)
  }

  /// Each value of `source` under a key that has the setting's type.
  private static func copy<Value>(
    _ source: [String: Any], _ pairs: [(String, WritableKeyPath<DockSettings, Value>)], to settings: inout DockSettings
  ) {
    for (key, path) in pairs {
      if let value = source[key] as? Value { settings[keyPath: path] = value }
    }
  }

  /// DockFix's click actions that Tsukumo has too.
  private static func clickAction(_ value: Any?) -> DockClickAction? {
    switch value as? String {
    case "activate": .bringForward
    case "minimize": .minimize
    case "hide": .hide
    case "hideOthers": .hideOthers
    case "revealInFinder": .showInFinder
    case "showAllWindows": .showAllWindows
    case "quit": .quit
    case "none": .nothing
    default: nil
    }
  }
}
