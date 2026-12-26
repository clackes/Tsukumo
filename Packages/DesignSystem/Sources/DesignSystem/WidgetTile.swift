// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import ModuleKit
import SwiftUI

/// Grid metrics shared by every island (DESIGN.md §2.1.2).
public enum WidgetMetrics {
  public static let cell: CGFloat = 76
  public static let gap: CGFloat = 8
  public static let radius: CGFloat = 18

  /// Point size of a widget of `size` cells, gaps included.
  public static func frame(_ size: WidgetSize) -> CGSize {
    CGSize(
      width: CGFloat(size.columns) * cell + CGFloat(size.columns - 1) * gap,
      height: CGFloat(size.rows) * cell + CGFloat(size.rows - 1) * gap)
  }
}

/// How a widget is on screen. Modules read it to pace their data.
public enum WidgetPresentation: Sendable {
  /// In an island the user opened: looked at for a moment, live data.
  case island
  /// Always on screen, inside Tsukumo's Dock: data at the module's resting pace, for the battery.
  case ambient
}

extension EnvironmentValues {
  @Entry public var widgetPresentation: WidgetPresentation = .island
  /// Opacity of the white behind a widget. The dock lets the user choose it.
  @Entry public var widgetBackgroundOpacity: Double = 0.07
  /// The tile's corners; the dock lets the user choose them (DockFix's tile corners).
  @Entry public var widgetCornerRadius: CGFloat = WidgetMetrics.radius
  /// One accent for every widget (the dock's choice); `nil` keeps each widget's own.
  @Entry public var widgetAccent: Color? = nil  // swiftlint:disable:this implicit_optional_initialization
}

/// Common surface of a widget: same shape, padding and title row for all modules.
public struct WidgetTile<Content: View>: View {
  private let symbol: String
  private let title: Text
  private let tint: Color
  private let content: Content
  @Environment(\.widgetAccent) private var accent

  public init(symbol: String, title: Text, tint: Color, @ViewBuilder content: () -> Content) {
    self.symbol = symbol
    self.title = title
    self.tint = tint
    self.content = content()
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: TsukumoTokens.Spacing.xs) {
      // In a 1×1 cell a long title would be cut: it shrinks a little, then only the icon stays.
      ViewThatFits(in: .horizontal) {
        HStack(spacing: TsukumoTokens.Spacing.xs) {
          Image(systemName: symbol).foregroundStyle(accent ?? tint)
          title.lineLimit(1).fixedSize()
        }
        HStack(spacing: TsukumoTokens.Spacing.xs) {
          Image(systemName: symbol).foregroundStyle(accent ?? tint)
          title.font(.system(size: 9.5, weight: .semibold)).lineLimit(1).fixedSize()
        }
        Image(systemName: symbol).foregroundStyle(accent ?? tint).accessibilityLabel(title)
      }
      .font(.system(size: 11, weight: .semibold))
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
    .modifier(WidgetSurface())
  }
}

/// A widget's surface without the title row, for widgets that draw everything
/// themselves (the Timer, Swivora's style): same shape, padding and background.
public struct WidgetSurface: ViewModifier {
  @Environment(\.widgetBackgroundOpacity) private var backgroundOpacity
  @Environment(\.widgetCornerRadius) private var radius

  public init() {}

  public func body(content: Content) -> some View {
    content
      .padding(TsukumoTokens.Spacing.sm + 2)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(
        .white.opacity(backgroundOpacity), in: RoundedRectangle(cornerRadius: radius, style: .continuous)
      )
      .overlay(
        RoundedRectangle(cornerRadius: radius, style: .continuous)
          .strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
      )
      .environment(\.colorScheme, .dark)
  }
}

/// Row of thin segments filled up to `fraction`: the level bar of the widgets. It does
/// not animate: widgets inside the Dock are always on screen and update at every sample,
/// and an animated step there re-renders the bar at the display's rate each time.
public struct SegmentedMeter: View {
  private let fraction: Double
  private let tint: Color
  private let segments: Int
  private let height: CGFloat
  @Environment(\.widgetAccent) private var accent

  public init(fraction: Double, tint: Color, segments: Int = 18, height: CGFloat = 14) {
    self.fraction = min(max(fraction, 0), 1)
    self.tint = tint
    self.segments = max(1, segments)
    self.height = height
  }

  public var body: some View {
    let filled = Int((fraction * Double(segments)).rounded())
    HStack(spacing: 2) {
      ForEach(0..<segments, id: \.self) { index in
        Capsule()
          .fill(index < filled ? AnyShapeStyle((accent ?? tint).gradient) : AnyShapeStyle(.white.opacity(0.12)))
          .frame(width: 2.5)
      }
    }
    .frame(height: height)
    .accessibilityHidden(true)
  }
}
