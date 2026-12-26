// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import DesignSystem
import Foundation

/// The bar's material (phase 5): Liquid Glass, the clearer glass, a plain colour, or
/// DockFix's 3D Shelf, a floor without a panel (DockShelf.swift).
enum DockBarStyle: String, Codable, CaseIterable, Sendable {
  case glass, clear, solid, shelf
}

/// The shape apps' icons are drawn in: their own, or cut to a circle.
enum DockIconShape: String, Codable, CaseIterable, Sendable {
  case system, circle
}

/// How open apps are marked, as DockFix's indicator styles: a dot under the icon, a
/// ring, a short bar, a plate or a card behind the icon, a picture of the user's, or
/// nothing.
enum DockIndicator: String, Codable, CaseIterable, Sendable {
  case dot, ring, bar, plate, card, image, none
}

/// How the bar looks (DESIGN.md §2.2.3, phase 5). Kept in the settings, and saved as a
/// theme file to share (`DockThemeFile`). DockFix's choices, measured on 21 Dec 2026:
/// a tint, opacity, a border and corners from 0 to 40 pt (22 by default).
struct DockLook: Codable, Equatable, Sendable {
  static let opacityRange: ClosedRange<Double> = 0.3...1
  static let cornerRange: ClosedRange<Double> = 0...40
  static let markOpacityRange: ClosedRange<Double> = 0.1...1
  static let markSizeRange: ClosedRange<Double> = 0.5...2
  /// DockFix's tile corners, from square to round at its standard 52 pt tile.
  static let tileCornerRange: ClosedRange<Double> = 0...26
  /// A minimised app's mark against an open one's, as DockFix's defaults: 25% and 55%.
  static let minimizedMarkShare = 0.25 / 0.55

  var style = DockBarStyle.glass
  /// The tint as `#RRGGBB`; nil for none.
  var tint: String?
  var opacity = 1.0
  /// Radius of the bar's corners, at most half its thickness.
  var corners = 22.0
  var border = false
  var iconShape = DockIconShape.system
  var indicator = DockIndicator.dot
  /// A second tint, for DockFix's two-tone bar: the tint runs into it along the bar.
  /// Nil (or no tint) for one colour.
  var tintEnd: String?
  /// The open apps' mark, as DockFix's indicator appearance: its colour (`#RRGGBB`; nil
  /// for the bar's ink, dark on a light bar and light on a dark one), its opacity and
  /// its size against the usual one.
  var markColor: String?
  var markOpacity = 0.75
  var markSize = 1.0
  /// The Image mark's picture: Tsukumo's copy of the file the user chose. Without one
  /// the mark is a dot. It stays on this Mac: theme and profile files leave it out.
  var markImage: String?
  /// DockFix's full-width bar: the glass runs edge to edge (less the distance from the
  /// screen's ends) and the tiles sit at its start, middle or end.
  var fullWidth = false
  var alignment = DockAlignment.center
  /// The front, hidden and minimised apps' marks (DockStateMarks.swift).
  var frontMark = DockStateMark()
  var hiddenMark = DockStateMark.hiddenDefault
  var minimizedMark = DockStateMark()
  /// DockFix's tile corners: one radius, in points at the standard tile's side, for
  /// the widgets' tiles and the plates Tsukumo draws (app folders, websites). Nil
  /// keeps each one's own. Apps' icons keep theirs: macOS draws their corners.
  var tileCorners: Double?

  init() {}

  init(
    style: DockBarStyle, tint: String? = nil, opacity: Double = 1, corners: Double = 22, border: Bool = false,
    iconShape: DockIconShape = .system, indicator: DockIndicator = .dot, tintEnd: String? = nil
  ) {
    self.style = style
    self.tint = tint
    self.opacity = opacity
    self.corners = corners
    self.border = border
    self.iconShape = iconShape
    self.indicator = indicator
    self.tintEnd = tintEnd
  }

  /// Keys missing in older saves or in a theme file keep their default; a style or
  /// shape from a newer version reads as the default too.
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let defaults = DockLook()
    style = (try? container.decodeIfPresent(DockBarStyle.self, forKey: .style)) ?? defaults.style
    tint = (try? container.decodeIfPresent(String.self, forKey: .tint)).flatMap(DockColor.normalized)
    opacity = (try? container.decodeIfPresent(Double.self, forKey: .opacity)) ?? defaults.opacity
    corners = (try? container.decodeIfPresent(Double.self, forKey: .corners)) ?? defaults.corners
    border = (try? container.decodeIfPresent(Bool.self, forKey: .border)) ?? defaults.border
    iconShape = (try? container.decodeIfPresent(DockIconShape.self, forKey: .iconShape)) ?? defaults.iconShape
    indicator = (try? container.decodeIfPresent(DockIndicator.self, forKey: .indicator)) ?? defaults.indicator
    tintEnd = (try? container.decodeIfPresent(String.self, forKey: .tintEnd)).flatMap(DockColor.normalized)
    markColor = (try? container.decodeIfPresent(String.self, forKey: .markColor)).flatMap(DockColor.normalized)
    markOpacity = (try? container.decodeIfPresent(Double.self, forKey: .markOpacity)) ?? defaults.markOpacity
    markSize = (try? container.decodeIfPresent(Double.self, forKey: .markSize)) ?? defaults.markSize
    markImage = try? container.decodeIfPresent(String.self, forKey: .markImage)
    fullWidth = (try? container.decodeIfPresent(Bool.self, forKey: .fullWidth)) ?? defaults.fullWidth
    alignment = (try? container.decodeIfPresent(DockAlignment.self, forKey: .alignment)) ?? defaults.alignment
    frontMark = (try? container.decodeIfPresent(DockStateMark.self, forKey: .frontMark)) ?? defaults.frontMark
    hiddenMark = (try? container.decodeIfPresent(DockStateMark.self, forKey: .hiddenMark)) ?? defaults.hiddenMark
    minimizedMark =
      (try? container.decodeIfPresent(DockStateMark.self, forKey: .minimizedMark)) ?? defaults.minimizedMark
    tileCorners = try? container.decodeIfPresent(Double.self, forKey: .tileCorners)
    self = clamped
  }

  var clamped: DockLook {
    var copy = self
    copy.opacity = opacity.clamped(to: Self.opacityRange)
    copy.corners = corners.clamped(to: Self.cornerRange)
    copy.tint = tint.flatMap(DockColor.normalized)
    copy.tintEnd = tintEnd.flatMap(DockColor.normalized)
    copy.markColor = markColor.flatMap(DockColor.normalized)
    copy.markOpacity = markOpacity.clamped(to: Self.markOpacityRange)
    copy.markSize = markSize.clamped(to: Self.markSizeRange)
    copy.tileCorners = tileCorners?.clamped(to: Self.tileCornerRange)
    return copy
  }

  /// The open apps' mark's colour: its own, or the bar's `ink`, at the mark's opacity;
  /// fully opaque for the app in front (DockFix's front mark), fainter for an app with
  /// every window minimised.
  func markInk(over ink: CGColor, front: Bool = false, minimized: Bool = false) -> CGColor {
    self.ink(mark(front: front, hidden: false, minimized: minimized), over: ink)
  }

  /// Where a two-tone tint starts and ends in the plate (unit coordinates, y up): along
  /// the bar, from its start (left, or the top on a side edge) to its end.
  static func gradientEnds(edge: DockEdge) -> (start: CGPoint, end: CGPoint) {
    edge == .bottom ? (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)) : (CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0))
  }

  /// The themes that come with Tsukumo. The first is the default look.
  static let presets: [(name: String, look: DockLook)] = [
    ("Glass", DockLook()),
    ("Clear", DockLook(style: .clear)),
    ("Ocean", DockLook(style: .glass, tint: "#1E6FD9")),
    ("Rose", DockLook(style: .glass, tint: "#E0457B")),
    ("Graphite", DockLook(style: .solid, tint: "#2B2B2E", opacity: 0.9, corners: 18, border: true)),
    ("Black", DockLook(style: .solid, tint: "#000000")),
    ("Midnight", DockLook(style: .solid, tint: "#101B33", border: true)),
    ("Shelf", DockLook(style: .shelf)),
    ("Paper", DockLook(style: .solid, tint: "#F2EFE9", opacity: 0.95, corners: 12, border: true)),
  ]

  /// The swatches offered for the tint, beside "None" and a colour of the user's own.
  static let swatches = [
    "#1E6FD9", "#5E5CE6", "#BF5AF2", "#E0457B", "#FF453A", "#FF9F0A", "#FFD60A", "#32D74B",
    "#64D2FF", "#8E8E93", "#2B2B2E", "#F2EFE9",
  ]
}

/// The dock's colours are the islands' too.
typealias DockColor = HexColor

/// A theme as a file: the bar's look and nothing else, so it can be shared.
struct DockThemeFile: Codable, Equatable, Sendable {
  static let kindName = "tsukumo.dock.theme"
  static let fileExtension = "json"

  var kind = Self.kindName
  var version = 1
  var name: String
  var look: DockLook

  init(name: String, look: DockLook) {
    self.name = name
    self.look = look.withoutPicture
  }

  func encoded() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(self)
  }

  /// A theme read from a file; nil if the file is something else.
  static func decode(_ data: Data) -> DockThemeFile? {
    guard var file = try? JSONDecoder().decode(DockThemeFile.self, from: data), file.kind == kindName else {
      return nil
    }
    file.look = file.look.withoutPicture
    return file
  }
}

/// Where the tiles sit on a full-width bar, along it: its start is the left end, or
/// the top on a side edge.
enum DockAlignment: String, Codable, CaseIterable, Sendable {
  case leading, center, trailing

  /// DockFix's names; "left"/"top" and "right"/"bottom" read as the ends too.
  init?(dockFix name: String) {
    switch name {
    case "leading", "start", "left", "top": self = .leading
    case "center", "middle": self = .center
    case "trailing", "end", "right", "bottom": self = .trailing
    default: return nil
    }
  }

  /// Where the tiles start along the view: in the middle, or at an end of the bar of
  /// `barLength` (itself in the middle of the view). Pure, so it is tested.
  static func restStart(mainLength: Double, restLength: Double, barLength: Double?, alignment: Self) -> Double {
    guard let barLength, barLength > restLength, alignment != .center else { return (mainLength - restLength) / 2 }
    let barStart = (mainLength - barLength) / 2
    return alignment == .leading ? barStart : barStart + barLength - restLength
  }
}
