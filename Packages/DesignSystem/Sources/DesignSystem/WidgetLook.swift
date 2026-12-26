// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import ModuleKit
import Observation
import SwiftUI

/// One accent for every widget, or each widget's own.
public enum WidgetAccent: String, Codable, CaseIterable, Sendable {
  case own, blue, purple, pink, orange, green, graphite

  public var color: Color? {
    switch self {
    case .own: nil
    case .blue: .blue
    case .purple: .purple
    case .pink: .pink
    case .orange: .orange
    case .green: .green
    case .graphite: .gray
    }
  }

  public var title: LocalizedStringKey {
    switch self {
    case .own: "Each widget's own"
    case .blue: "Blue"
    case .purple: "Purple"
    case .pink: "Pink"
    case .orange: "Orange"
    case .green: "Green"
    case .graphite: "Graphite"
    }
  }
}

/// How the widgets look, the same in the dock, the edge islands, the strip and the notch.
public struct WidgetLook: Codable, Equatable, Sendable {
  public static let backgroundRange: ClosedRange<Double> = 0...0.6
  /// The dock's standard tile, which `corners` are measured on.
  public static let standardTile = 52.0

  /// Opacity of the white behind each widget.
  public var background = 0.07
  public var accent = WidgetAccent.own
  /// The tiles' radius in points on the dock's standard tile; nil for the widgets' own.
  public var corners: Double?
  public var clock = DockClockStyle()
  /// Now Playing on the widgets' background, not on its cover's colours.
  public var nowPlayingGlass = false
  public var musicApp = MusicApp.automatic

  public init() {}

  /// Keys missing in older saves keep their default; unknown values too.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let defaults = WidgetLook()
    background = (try? container.decodeIfPresent(Double.self, forKey: .background)) ?? defaults.background
    background = min(max(background, Self.backgroundRange.lowerBound), Self.backgroundRange.upperBound)
    accent = (try? container.decodeIfPresent(WidgetAccent.self, forKey: .accent)) ?? defaults.accent
    corners = try? container.decodeIfPresent(Double.self, forKey: .corners)
    clock = (try? container.decodeIfPresent(DockClockStyle.self, forKey: .clock)) ?? defaults.clock
    nowPlayingGlass =
      (try? container.decodeIfPresent(Bool.self, forKey: .nowPlayingGlass)) ?? defaults.nowPlayingGlass
    musicApp = (try? container.decodeIfPresent(MusicApp.self, forKey: .musicApp)) ?? defaults.musicApp
  }

  /// The tiles' radius at the islands' cell.
  public var cornerRadius: CGFloat {
    corners.map { CGFloat($0 / Self.standardTile) * WidgetMetrics.cell } ?? WidgetMetrics.radius
  }
}

/// The widgets' look in use. The first time it is the dock's, where it used to be kept;
/// without a dock saved, the islands' look as it was.
@MainActor
@Observable
public final class SharedWidgetLook: SharedSetting {
  public var look: WidgetLook {
    didSet { if look != oldValue { storage.set(look, forKey: Self.key) } }
  }
  @ObservationIgnored private let storage: SharedStorage
  private static let key = "widgetLook"

  public init(storage: SharedStorage) {
    self.storage = storage
    if let saved: WidgetLook = storage.value(forKey: Self.key) {
      look = saved
    } else {
      look = storage.former(DockWidgetLook.self, forKey: "settings", moduleID: "dock")?.look ?? WidgetLook()
      storage.set(look, forKey: Self.key)
    }
  }
}

/// The widgets' part of the dock's saved settings.
private struct DockWidgetLook: Decodable {
  struct Bar: Decodable { var tileCorners: Double? }
  var widgetOpacity: Double?
  var widgetAccent: WidgetAccent?
  var clockStyle: DockClockStyle?
  var nowPlayingGlass: Bool?
  var musicApp: MusicApp?
  var look: WidgetLook {
    var look = WidgetLook()
    look.background = widgetOpacity ?? 0.2
    look.accent = widgetAccent ?? .own
    look.corners = bar?.tileCorners
    look.clock = clockStyle ?? DockClockStyle()
    look.nowPlayingGlass = nowPlayingGlass ?? false
    look.musicApp = musicApp ?? .automatic
    return look
  }
  private var bar: Bar?

  private enum CodingKeys: String, CodingKey {
    case widgetOpacity, widgetAccent, clockStyle, nowPlayingGlass, musicApp
    case bar = "look"
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    widgetOpacity = try? container.decodeIfPresent(Double.self, forKey: .widgetOpacity)
    widgetAccent = try? container.decodeIfPresent(WidgetAccent.self, forKey: .widgetAccent)
    clockStyle = try? container.decodeIfPresent(DockClockStyle.self, forKey: .clockStyle)
    nowPlayingGlass = try? container.decodeIfPresent(Bool.self, forKey: .nowPlayingGlass)
    musicApp = try? container.decodeIfPresent(MusicApp.self, forKey: .musicApp)
    bar = try? container.decodeIfPresent(Bar.self, forKey: .bar)
  }
}

extension View {
  /// Gives the widgets inside the chosen look.
  public func widgetLook(_ look: WidgetLook) -> some View {
    environment(\.widgetBackgroundOpacity, look.background)
      .environment(\.widgetAccent, look.accent.color)
      .environment(\.widgetCornerRadius, look.cornerRadius)
      .environment(\.dockClockStyle, look.clock)
      .environment(\.nowPlayingGlass, look.nowPlayingGlass)
      .environment(\.preferredMusicApp, look.musicApp)
  }
}
