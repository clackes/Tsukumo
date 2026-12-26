// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import SwiftUI

/// NotchNook's workspace menu: in the open island's notch band, left of the notch, one
/// icon per page (the player, then each widget page) in a capsule, the current one on
/// a highlight that slides to the page chosen. Shown only when there is more than one
/// page; hidden while the widgets are being edited. Swipes still turn the pages.
struct IslandPageCapsule: View {
  let count: Int
  let current: Int
  /// The user's name for a page, if it has one.
  var name: (Int) -> String? = { _ in nil }
  let choose: (Int) -> Void
  @Namespace private var highlight

  static let iconWidth: CGFloat = 26
  static let height: CGFloat = 22
  /// Up to this many icons; further widget pages are still reached by swiping.
  static let maxIcons = 6

  /// The capsule placed in the notch band, or nothing when it has no use.
  @ViewBuilder
  static func band(model: IslandModel, showPage: @escaping (Int) -> Void) -> some View {
    if model.pageCount > 1, model.board?.isBusy != true {
      IslandPageCapsule(count: model.pageCount, current: model.currentPageIndex, name: model.pageName, choose: showPage)
        .padding(.leading, TsukumoTokens.Spacing.lg)
        .frame(height: model.notch.rect.height)
    }
  }

  var body: some View {
    HStack(spacing: 0) {
      ForEach(0..<min(count, Self.maxIcons), id: \.self) { index in
        icon(index)
      }
    }
    .padding(2)
    .background(Capsule().fill(.white.opacity(0.1)))
    .animation(.snappy(duration: 0.25), value: current)
  }

  private func icon(_ index: Int) -> some View {
    Button {
      choose(index)
    } label: {
      Image(systemName: Self.symbol(index))
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(index == current ? .white : .white.opacity(0.55))
        .frame(width: Self.iconWidth, height: Self.height - 4)
        .background {
          if index == current {
            Capsule().fill(.white.opacity(0.22)).matchedGeometryEffect(id: "page", in: highlight)
          }
        }
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .help(label(index))
    .accessibilityLabel(label(index))
    .accessibilityAddTraits(index == current ? .isSelected : [])
  }

  private func label(_ index: Int) -> Text {
    if let name = name(index) { return Text(verbatim: name) }
    return index == 0 ? Text("Player") : Text("Widgets, page \(index)")
  }

  static func symbol(_ index: Int) -> String {
    index == 0 ? "music.note" : "square.grid.2x2.fill"
  }
}

extension IslandModel {
  /// The player, then every widget page.
  var pageCount: Int { 1 + (board?.grid.pages.count ?? 0) }

  func pageName(_ index: Int) -> String? { index == 0 ? nil : board?.name(ofPage: index - 1) }

  /// 0 for the player, then the widget page shown, counted from 1.
  var currentPageIndex: Int { showsWidgets ? (board?.currentPage ?? 0) + 1 : 0 }
}

extension IslandModule {
  /// A page chosen in the capsule; nothing while the widgets are being edited.
  func showPage(_ index: Int) {
    guard let model, model.board?.isBusy != true, model.turnPage(index - model.currentPageIndex) else { return }
    update()
  }
}
