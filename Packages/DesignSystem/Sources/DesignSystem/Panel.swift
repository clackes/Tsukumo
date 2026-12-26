// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-FileCopyrightText: 2026 Vorssaint
// SPDX-License-Identifier: GPL-3.0-only

// The menu bar panel's look: cards, rows, section titles, tabs and footer buttons.
// Metrics and colours follow Vorssaint's menu panel (GPL-3.0-or-later), adapted to
// Tsukumo's views; see Docs/RESEARCH-VORSSAINT.md. No Vorssaint branding is used.

import AppKit
import SwiftUI

public enum PanelMetrics {
  public static let width: CGFloat = 332
  public static let padding: CGFloat = 12
  public static var contentWidth: CGFloat { width - padding * 2 }
  public static let cardRadius: CGFloat = 10
  public static let iconWidth: CGFloat = 22
  public static let iconSpacing: CGFloat = 9
  public static let rowHorizontalInset: CGFloat = 10
  public static let rowVerticalInset: CGFloat = 8
  /// Where a hairline between rows starts: after the icon column.
  public static var separatorInset: CGFloat { rowHorizontalInset + iconWidth + iconSpacing }
}

/// Card and outline colours for light and dark, stronger with Increase Contrast.
public enum PanelColors {
  public static func cardFill(_ scheme: ColorScheme) -> Color {
    scheme == .light ? .white.opacity(0.38) : .white.opacity(0.075)
  }

  public static func border(_ scheme: ColorScheme) -> Color {
    let raised = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    return scheme == .light ? .black.opacity(raised ? 0.24 : 0.09) : .white.opacity(raised ? 0.28 : 0.11)
  }

  public static func selectedFill(_ scheme: ColorScheme) -> Color {
    .accentColor.opacity(scheme == .light ? 0.13 : 0.20)
  }
}

/// Small capitals above a card: "SYSTEM", "MODULES".
public struct PanelSectionTitle<Trailing: View>: View {
  private let title: Text
  private let trailing: Trailing

  public init(_ title: Text, @ViewBuilder trailing: () -> Trailing) {
    self.title = title
    self.trailing = trailing()
  }

  public var body: some View {
    HStack(spacing: TsukumoTokens.Spacing.xs) {
      title
        .textCase(.uppercase)
        .font(.system(size: 10, weight: .semibold))
        .kerning(0.5)
        .foregroundStyle(.secondary)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      trailing.font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
    }
  }
}

extension PanelSectionTitle where Trailing == EmptyView {
  public init(_ title: Text) {
    self.init(title) { EmptyView() }
  }
}

private struct PanelCardModifier: ViewModifier {
  let padded: Bool
  @Environment(\.colorScheme) private var scheme

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: PanelMetrics.cardRadius, style: .continuous)
    content
      .padding(padded ? 10 : 0)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(PanelColors.cardFill(scheme), in: shape)
      .overlay(shape.strokeBorder(PanelColors.border(scheme), lineWidth: 0.7))
  }
}

extension View {
  /// The rounded card behind every panel section. A card of rows is not padded:
  /// each row brings its insets, so highlights and hairlines reach the edges.
  public func panelCard(padded: Bool = true) -> some View {
    modifier(PanelCardModifier(padded: padded))
  }
}

/// One card for a list of rows, split by hairlines that start after the icons.
public struct PanelRows<Content: View>: View {
  private let content: Content

  public init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  public var body: some View {
    VStack(spacing: 0) {
      Group(subviews: content) { subviews in
        ForEach(subviews) { subview in
          if subview.id != subviews.first?.id {
            Divider().padding(.leading, PanelMetrics.separatorInset)
          }
          subview
        }
      }
    }
    .panelCard(padded: false)
  }
}

/// A row: accent icon, title, optional caption, then a switch, a value or a chevron.
public struct PanelRow<Accessory: View>: View {
  private let symbol: String
  private let title: Text
  private let caption: Text?
  private let tint: Color
  private let accessory: Accessory

  public init(
    symbol: String, title: Text, caption: Text? = nil, tint: Color = .accentColor,
    @ViewBuilder accessory: () -> Accessory
  ) {
    self.symbol = symbol
    self.title = title
    self.caption = caption
    self.tint = tint
    self.accessory = accessory()
  }

  public var body: some View {
    HStack(spacing: PanelMetrics.iconSpacing) {
      Image(systemName: symbol)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(tint)
        .frame(width: PanelMetrics.iconWidth)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        title.font(.system(size: 12, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
        if let caption {
          caption.font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: TsukumoTokens.Spacing.xs)
      accessory
    }
    .padding(.horizontal, PanelMetrics.rowHorizontalInset)
    .padding(.vertical, PanelMetrics.rowVerticalInset)
    .accessibilityElement(children: .combine)
  }
}

extension PanelRow where Accessory == EmptyView {
  public init(symbol: String, title: Text, caption: Text? = nil, tint: Color = .accentColor) {
    self.init(symbol: symbol, title: title, caption: caption, tint: tint) { EmptyView() }
  }
}

/// A row with a switch on the right.
public struct PanelToggleRow: View {
  private let symbol: String
  private let title: Text
  private let caption: Text?
  private let tint: Color
  @Binding private var isOn: Bool

  public init(symbol: String, title: Text, caption: Text? = nil, tint: Color = .accentColor, isOn: Binding<Bool>) {
    self.symbol = symbol
    self.title = title
    self.caption = caption
    self.tint = tint
    self._isOn = isOn
  }

  public var body: some View {
    PanelRow(symbol: symbol, title: title, caption: caption, tint: tint) {
      Toggle(isOn: $isOn) { title }
        .toggleStyle(.switch)
        .controlSize(.small)
        .labelsHidden()
    }
  }
}

/// A whole row as a button, with a hover highlight and a chevron (or a value).
public struct PanelButtonRow<Trailing: View>: View {
  private let symbol: String
  private let title: Text
  private let caption: Text?
  private let tint: Color
  private let trailing: Trailing
  private let action: () -> Void
  @State private var hovering = false

  public init(
    symbol: String, title: Text, caption: Text? = nil, tint: Color = .accentColor,
    action: @escaping () -> Void, @ViewBuilder trailing: () -> Trailing
  ) {
    self.symbol = symbol
    self.title = title
    self.caption = caption
    self.tint = tint
    self.action = action
    self.trailing = trailing()
  }

  public var body: some View {
    Button(action: action) {
      PanelRow(symbol: symbol, title: title, caption: caption, tint: tint) { trailing }
        .background(
          RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Color.primary.opacity(hovering ? 0.06 : 0))
            .padding(3)
        )
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
  }
}

extension PanelButtonRow where Trailing == PanelChevron {
  public init(
    symbol: String, title: Text, caption: Text? = nil, tint: Color = .accentColor, action: @escaping () -> Void
  ) {
    self.init(symbol: symbol, title: title, caption: caption, tint: tint, action: action) { PanelChevron() }
  }
}

public struct PanelChevron: View {
  public init() {}

  public var body: some View {
    Image(systemName: "chevron.right")
      .font(.system(size: 10, weight: .semibold))
      .foregroundStyle(.tertiary)
      .accessibilityHidden(true)
  }
}

/// One tab of the panel: an SF Symbol, with its name for VoiceOver and the tooltip.
public struct PanelTab<ID: Hashable>: Identifiable {
  public let id: ID
  public let symbol: String
  public let title: Text

  public init(id: ID, symbol: String, title: Text) {
    self.id = id
    self.symbol = symbol
    self.title = title
  }
}

/// Icon-only tabs inside a rounded pill; the selected one is tinted with the accent.
public struct PanelTabBar<ID: Hashable>: View {
  private let tabs: [PanelTab<ID>]
  @Binding private var selection: ID
  @Environment(\.colorScheme) private var scheme

  public init(tabs: [PanelTab<ID>], selection: Binding<ID>) {
    self.tabs = tabs
    self._selection = selection
  }

  public var body: some View {
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    HStack(spacing: 2) {
      ForEach(tabs) { tab in
        let isSelected = tab.id == selection
        Button {
          selection = tab.id
        } label: {
          Image(systemName: tab.symbol)
            .font(.system(size: 13.5, weight: .semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.86))
        .background(
          RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(isSelected ? PanelColors.selectedFill(scheme) : .clear)
        )
        .help(tab.title)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .padding(4)
    .background(PanelColors.cardFill(scheme), in: shape)
    .overlay(shape.strokeBorder(PanelColors.border(scheme), lineWidth: 0.7))
  }
}

/// The footer's equal-width buttons: Settings, Quit.
public struct PanelFooterButton: View {
  private let title: Text
  private let symbol: String
  private let action: () -> Void
  @Environment(\.colorScheme) private var scheme
  @State private var hovering = false

  public init(_ title: Text, symbol: String, action: @escaping () -> Void) {
    self.title = title
    self.symbol = symbol
    self.action = action
  }

  public var body: some View {
    let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
    Button(action: action) {
      Label {
        title
      } icon: {
        Image(systemName: symbol)
      }
      .font(.system(size: 11, weight: .medium))
      .lineLimit(1)
      .minimumScaleFactor(0.78)
      .frame(maxWidth: .infinity, minHeight: 28)
      .background(PanelColors.cardFill(scheme).opacity(hovering ? 1.8 : 1), in: shape)
      .overlay(shape.strokeBorder(PanelColors.border(scheme), lineWidth: 0.8))
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .foregroundStyle(.secondary)
    .onHover { hovering = $0 }
  }
}

// swiftlint:disable implicit_optional_initialization
extension EnvironmentValues {
  /// Closes Tsukumo's menu panel, for a module tab whose job is done (Clipboard's
  /// "close after copying"); nil outside the panel.
  @Entry public var closePanel: (() -> Void)? = nil
}
// swiftlint:enable implicit_optional_initialization
