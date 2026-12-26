// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// The looks shared with the rest of the app: the islands' own and the widgets'.
@MainActor
struct IslandLooks {
  let islands: SharedIslandLook
  let widgets: SharedWidgetLook

  init(settings: ModuleSettingsStore) {
    islands = settings.shared(SharedIslandLook.self)
    widgets = settings.shared(SharedWidgetLook.self)
  }
}

/// State of one edge island: where it is, whether it is out, and its board.
@MainActor
@Observable
final class EdgeIslandModel {
  /// Changes when the island is dragged to the other edge.
  var side: EdgeSide
  let board: WidgetBoardModel
  /// The widgets exist. Set before the island moves: building them takes a few frames,
  /// which would be missing from the start of the animation.
  var isBuilt = false
  /// Grown out of the edge; animated by the controller.
  var isRevealed = false
  /// Off the edge, under the pointer: rounded all around.
  var isMoving = false
  /// A view a widget asked to show in place of the pages (the month, from a clock),
  /// until Back, edit mode, the library or the island hiding.
  var detail: AnyView?

  init(side: EdgeSide, grid: WidgetGrid) {
    self.side = side
    self.board = WidgetBoardModel(grid: grid)
    board.chrome = .island
  }

  /// `true` while the island must not hide by itself.
  var isBusy: Bool { board.isBusy }
}

struct EdgeIslandView: View {
  let model: EdgeIslandModel
  let catalog: WidgetCatalog
  let looks: IslandLooks

  static let padding: CGFloat = 12
  static let fillet: CGFloat = 16
  /// Swivora's page dots sit in a row above the widgets.
  static let headerHeight = WidgetBoardHeader.height
  static let headerGap: CGFloat = 8
  static var gridSize: CGSize {
    WidgetMetrics.frame(WidgetSize(columns: IslandsLayout.columns, rows: IslandsLayout.rows))
  }
  static var contentSize: CGSize {
    CGSize(
      width: gridSize.width + padding * 2,
      height: headerHeight + headerGap + gridSize.height + WidgetBoardFooter.height + padding * 3)
  }
  /// Window size: the content plus the fillets above and below.
  static var panelSize: CGSize {
    CGSize(width: contentSize.width, height: contentSize.height + fillet * 2)
  }

  var body: some View {
    let revealed = model.isRevealed
    ZStack(alignment: model.side == .left ? .leading : .trailing) {
      surface
        // Grows out of the edge: from a short sliver to the full island.
        .frame(
          width: revealed ? Self.panelSize.width : 6,
          height: revealed ? Self.panelSize.height : Self.panelSize.height * 0.3)
      // The widgets exist only while the island is out: in a closed island the camera,
      // the samplers and the subscriptions stop with their views (onDisappear).
      if model.isBuilt {
        VStack(spacing: 0) {
          Group {
            if model.detail == nil || model.board.showsLibrary {
              WidgetBoardHeader(model: model.board)
            } else {
              backButton
            }
          }
          .padding(.bottom, Self.headerGap)
          if model.board.showsLibrary {
            WidgetLibraryList(model: model.board, catalog: catalog)
              .frame(width: Self.gridSize.width, height: Self.gridSize.height)
          } else if let detail = model.detail {
            detail.frame(width: Self.gridSize.width, height: Self.gridSize.height, alignment: .top)
          } else {
            pages
              .environment(\.showWidgetDetail) { view in withAnimation(.snappy) { model.detail = view } }
          }
          WidgetBoardFooter(model: model.board)
            .padding(.top, Self.padding)
        }
        .padding(Self.padding)
        .frame(width: Self.contentSize.width, height: Self.contentSize.height)
        .modifier(Reveal(isOn: revealed))
      }
    }
    .frame(
      width: Self.panelSize.width, height: Self.panelSize.height, alignment: model.side == .left ? .leading : .trailing
    )
    .widgetLook(looks.widgets.look)
    .environment(\.colorScheme, .dark)
    // The island opens on its pages again.
    .onChange(of: model.isRevealed) { if !model.isRevealed { model.detail = nil } }
    .onChange(of: model.board.isBusy) { if model.board.isBusy { model.detail = nil } }
  }

  @ViewBuilder private var surface: some View {
    let look = looks.islands.look
    if model.isMoving {
      IslandSurface(RoundedRectangle(cornerRadius: look.corners, style: .continuous), look: look)
        .padding(.vertical, Self.fillet)
    } else {
      IslandSurface(PeninsulaShape(side: model.side, fillet: Self.fillet, corner: look.corners), look: look)
    }
  }

  private var backButton: some View {
    HStack {
      Button {
        withAnimation(.snappy) { model.detail = nil }
      } label: {
        Label("Back", systemImage: "chevron.left")
          .font(.system(size: 10, weight: .semibold))
          .padding(.horizontal, 8)
          .frame(height: Self.headerHeight)
          .background(.white.opacity(0.12), in: Capsule())
      }
      .buttonStyle(.plain)
      .keyboardShortcut(.cancelAction)
      Spacer()
    }
    .frame(height: Self.headerHeight)
  }

  private var pages: some View {
    ScrollViewReader { proxy in
      ScrollView(.horizontal) {
        LazyHStack(spacing: 0) {
          // A page of widgets whose modules are all off is skipped (`shownPages`). Each
          // page carries its widgets: a page going away (Undo, Done) is updated once more
          // with its old index, and looking that up in the grid crashed (23 Dec 2026).
          let pages = model.board.grid.pages
          ForEach(model.board.shownPages.map { ShownPage(index: $0, placements: pages[$0]) }) { page in
            WidgetPageGrid(placements: page.placements, model: model.board, catalog: catalog)
              .frame(width: Self.gridSize.width, height: Self.gridSize.height, alignment: .topLeading)
              .id(page.index)
          }
        }
        .scrollTargetLayout()
      }
      .scrollTargetBehavior(.paging)
      .scrollPosition(id: Binding(get: { model.board.currentPage }, set: { model.board.page = $0 }))
      .scrollIndicators(.never)
      // While editing, horizontal drags move widgets instead of pages.
      .scrollDisabled(model.board.isEditing)
      .frame(width: Self.gridSize.width, height: Self.gridSize.height)
      // A scroll view that appears (library closed after adding a widget, a page added)
      // starts at the first page whatever the binding says: it is brought to the current one.
      .onAppear {
        let page = model.board.currentPage
        Task { @MainActor in proxy.scrollTo(page, anchor: .leading) }
      }
      // A page that comes or goes ("+", Done) rebuilds the scroll view: a page added
      // was not laid out yet when the board showed it, and the view stayed where it was
      // (23 Dec 2026), also when scrolled to on the next turn of the run loop.
      .id(model.board.grid.pages.count)
    }
  }
}

private struct ShownPage: Identifiable {
  let index: Int
  let placements: [WidgetPlacement]
  var id: Int { index }
}

/// The content fades in from a blur while the black shape grows out of the edge. No
/// scale: the paging scroll view, laid out under one, stayed 1–2 pt off its page with
/// the next page showing at the side, until the next redraw (three launches out of
/// three on 23 Dec 2026, none without the scale).
private struct Reveal: ViewModifier {
  let isOn: Bool

  func body(content: Content) -> some View {
    content
      .opacity(isOn ? 1 : 0)
      .blur(radius: isOn ? 0 : 8)
  }
}
