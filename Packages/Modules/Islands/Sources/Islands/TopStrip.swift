// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// Grid and first content of the strip beside the notch (DESIGN.md §2.1.9): one row,
/// as Swivora's strip under the menu bar.
enum TopStripLayout {
  static let columns = 8
  static let rows = 1
  static let key = "layout.top"
  /// The World Clocks widget four across: the strip is the only board wide enough.
  static let clocksRow = WidgetSize(columns: 4, rows: 1)

  /// Swivora's strip without the network: the date tile, the week, then four clocks.
  /// All three are this module's, so the strip is whole with the Island module off.
  static func defaultGrid() -> WidgetGrid {
    var grid = WidgetGrid(columns: columns, rows: rows)
    grid.add("islands.today", size: .small)
    grid.add("islands.week", size: .wide)
    grid.add("islands.worldclocks", size: clocksRow)
    return grid
  }

  static func validated(_ grid: WidgetGrid?) -> WidgetGrid {
    guard let grid, grid.columns == columns, grid.rows == rows, grid.pages.count == 1 else { return defaultGrid() }
    return grid
  }
}

/// The side of the notch the strip is on and how far from it: 0 beside it, 1 at the
/// screen's end.
struct StripSpot: Codable, Equatable, Sendable {
  var side = EdgeSide.left
  var distance = 0.0
}

/// Where the strip goes: under the menu bar, its right end beside the notch. Pure, so
/// it is tested.
enum TopStripGeometry {
  /// Between the strip and the notch.
  static let notchGap: CGFloat = 10
  /// A screen without a notch gets the strip where a notch's left side would be.
  static let missingNotchHalfWidth: CGFloat = 110

  /// The strip's frame for a size, on a screen whose menu bar is `menuBarHeight` tall;
  /// `notch` is its left and right sides, `nil` without one. `spot` is where the user
  /// moved the strip.
  static func frame(
    size: CGSize, screen: CGRect, menuBarHeight: CGFloat, notch: ClosedRange<CGFloat>?, spot: StripSpot = StripSpot()
  ) -> CGRect {
    let width = size.width.rounded(.up)
    let height = size.height.rounded(.up)
    let area = room(on: spot.side, screen: screen, notch: notch)
    let free = max(area.upperBound - area.lowerBound - width, 0) * spot.distance
    let originX =
      spot.side == .left
      ? max(area.lowerBound, area.upperBound - width - free)
      : max(min(area.lowerBound + free, screen.maxX - width), screen.minX)
    let top = screen.maxY - menuBarHeight.rounded(.up)
    return CGRect(x: originX.rounded(), y: top - height, width: width, height: height)
  }

  /// The strip never goes under the notch: it has the room on one side of it.
  private static func room(on side: EdgeSide, screen: CGRect, notch: ClosedRange<CGFloat>?) -> ClosedRange<CGFloat> {
    let notch = notch ?? (screen.midX - missingNotchHalfWidth)...(screen.midX + missingNotchHalfWidth)
    return side == .left
      ? screen.minX...max(screen.minX, (notch.lowerBound - notchGap).rounded(.down))
      : min(screen.maxX, (notch.upperBound + notchGap).rounded(.up))...screen.maxX
  }

  /// Where a strip dropped at `frame` stays; close to the notch it is beside it.
  static func spot(for frame: CGRect, screen: CGRect, notch: ClosedRange<CGFloat>?) -> StripSpot {
    let side: EdgeSide = frame.midX < screen.midX ? .left : .right
    let area = room(on: side, screen: screen, notch: notch)
    let free = area.upperBound - area.lowerBound - frame.width
    guard free > 0 else { return StripSpot(side: side) }
    let away = side == .left ? area.upperBound - frame.maxX : frame.minX - area.lowerBound
    let distance = min(max(Double(away / free), 0), 1)
    return StripSpot(side: side, distance: distance < 0.06 ? 0 : distance)
  }
}

/// State of the strip: its widgets and whether it is out.
@MainActor
@Observable
final class TopStripModel {
  let board: WidgetBoardModel
  /// Grown out from under the menu bar; animated by the controller.
  var isRevealed = false
  /// The widgets exist: set before the strip moves, as the edge islands'.
  var isBuilt = false
  /// The Timer just reached zero: a card with Repeat and Stop leads the strip, as
  /// NotchNook's cards under the notch (DESIGN.md §2.1.9).
  var finishedTimer: TimeInterval?
  @ObservationIgnored var onRepeatTimer: (() -> Void)?
  @ObservationIgnored var onDismissTimer: (() -> Void)?
  /// The month a clock or the date asked for, under the widgets, until Back, edit mode
  /// or the strip going away.
  var detail: AnyView?

  static let padding: CGFloat = 10
  static let fillet: CGFloat = 14
  static let libraryHeight: CGFloat = 200
  static let backHeight: CGFloat = 18
  /// From this width of the row the month and the day's events go side by side.
  static let wideDetailWidth: CGFloat = 420

  /// The month under the widgets, below Back: as wide as the row when it has room.
  static func detailSize(rowWidth: CGFloat) -> CGSize {
    rowWidth >= wideDetailWidth ? CGSize(width: rowWidth, height: 200) : CGSize(width: 210, height: 300)
  }

  init(grid: WidgetGrid) {
    board = WidgetBoardModel(grid: grid)
    board.maxPages = 1
  }

  /// Widgets in the strip, left to right; those of a module that is off take no room.
  func shown(in catalog: WidgetCatalog) -> [WidgetPlacement] {
    (board.grid.pages.first ?? []).filter { catalog.descriptor($0.widgetID) != nil }.sorted { $0.column < $1.column }
  }

  /// The row: the Timer's card, if any, and the widgets.
  func rowWidth(in catalog: WidgetCatalog) -> CGFloat {
    let card = finishedTimer == nil ? 0 : WidgetMetrics.frame(.wide).width + WidgetMetrics.gap
    return Self.contentWidth(shown(in: catalog)) + card
  }

  /// Width of the widgets side by side; an empty strip keeps one cell for "+".
  static func contentWidth(_ placements: [WidgetPlacement]) -> CGFloat {
    guard !placements.isEmpty else { return WidgetMetrics.cell }
    let widths = placements.map { WidgetMetrics.frame($0.size).width }
    return widths.reduce(0, +) + WidgetMetrics.gap * CGFloat(placements.count - 1)
  }

  static var gridWidth: CGFloat { WidgetMetrics.frame(WidgetSize(columns: TopStripLayout.columns, rows: 1)).width }

  /// The window: the content, the padding, and the fillets on both sides where it meets
  /// the menu bar. Editing shows the whole row (or the library) with the board's buttons.
  func panelSize(in catalog: WidgetCatalog) -> CGSize {
    let content: CGSize
    if board.isBusy {
      let height = board.showsLibrary ? Self.libraryHeight : WidgetMetrics.cell
      content = CGSize(width: Self.gridWidth, height: height + WidgetBoardFooter.height + Self.padding)
    } else {
      let row = rowWidth(in: catalog)
      if detail == nil {
        content = CGSize(width: row, height: WidgetMetrics.cell)
      } else {
        let month = Self.detailSize(rowWidth: row)
        let below = WidgetMetrics.gap + Self.backHeight + WidgetMetrics.gap + month.height
        content = CGSize(width: max(row, month.width), height: WidgetMetrics.cell + below)
      }
    }
    return CGSize(
      width: content.width + Self.padding * 2 + Self.fillet * 2, height: content.height + Self.padding * 2)
  }
}

/// A black band that hangs from the menu bar, as the notch does from the top: flush
/// along the top, with concave fillets where it meets the menu bar and rounded corners
/// at the bottom.
struct TopPeninsulaShape: Shape {
  var fillet: CGFloat = 14
  var corner: CGFloat = 24

  func path(in rect: CGRect) -> Path {
    let width = rect.width
    let height = rect.height
    let fillet = min(fillet, width / 4, height / 2)
    let corner = min(corner, (width - 2 * fillet) / 2, height - fillet)
    var path = Path()
    path.move(to: .zero)
    path.addQuadCurve(to: CGPoint(x: fillet, y: fillet), control: CGPoint(x: fillet, y: 0))
    path.addLine(to: CGPoint(x: fillet, y: height - corner))
    path.addQuadCurve(to: CGPoint(x: fillet + corner, y: height), control: CGPoint(x: fillet, y: height))
    path.addLine(to: CGPoint(x: width - fillet - corner, y: height))
    path.addQuadCurve(
      to: CGPoint(x: width - fillet, y: height - corner), control: CGPoint(x: width - fillet, y: height))
    path.addLine(to: CGPoint(x: width - fillet, y: fillet))
    path.addQuadCurve(to: CGPoint(x: width, y: 0), control: CGPoint(x: width - fillet, y: 0))
    path.closeSubpath()
    return path.offsetBy(dx: rect.minX, dy: rect.minY)
  }
}

struct TopStripView: View {
  let model: TopStripModel
  let catalog: WidgetCatalog
  let looks: IslandLooks

  var body: some View {
    let revealed = model.isRevealed
    let size = model.panelSize(in: catalog)
    ZStack(alignment: .top) {
      let look = looks.islands.look
      IslandSurface(TopPeninsulaShape(fillet: TopStripModel.fillet, corner: look.corners * 0.8), look: look)
        // Grows down from the menu bar: from a thin line to the whole strip.
        .frame(width: size.width, height: revealed ? size.height : 4)
      // The widgets exist only while the strip is out, so their sources stop with them.
      if model.isBuilt {
        Group {
          if model.board.isBusy { editor } else { strip }
        }
        .padding(TopStripModel.padding)
        .padding(.horizontal, TopStripModel.fillet)
        .opacity(revealed ? 1 : 0)
        .scaleEffect(revealed ? 1 : 0.94, anchor: .top)
      }
    }
    .frame(width: size.width, height: size.height, alignment: .top)
    .widgetLook(looks.widgets.look)
    .environment(\.colorScheme, .dark)
    .onChange(of: model.isRevealed) { if !model.isRevealed { model.detail = nil } }
    .onChange(of: model.board.isBusy) { if model.board.isBusy { model.detail = nil } }
  }

  /// The widgets; a clock or the date clicked shows the month under them.
  private var strip: some View {
    VStack(alignment: .leading, spacing: WidgetMetrics.gap) {
      row
        .environment(\.showWidgetDetail) { view in withAnimation(.snappy) { model.detail = view } }
      if let detail = model.detail {
        Button {
          withAnimation(.snappy) { model.detail = nil }
        } label: {
          Label("Back", systemImage: "chevron.left")
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 8)
            .frame(height: TopStripModel.backHeight)
            .background(.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        let month = TopStripModel.detailSize(rowWidth: model.rowWidth(in: catalog))
        detail
          .environment(\.widgetDetailIsWide, month.width >= TopStripModel.wideDetailWidth)
          .frame(width: month.width, height: month.height, alignment: .top)
      }
    }
  }

  private var row: some View {
    let placements = model.shown(in: catalog)
    return HStack(spacing: WidgetMetrics.gap) {
      if let duration = model.finishedTimer {
        TimerFinishedCard(
          duration: duration, repeatTimer: { model.onRepeatTimer?() }, dismiss: { model.onDismissTimer?() }
        )
        .frame(width: WidgetMetrics.frame(.wide).width, height: WidgetMetrics.cell)
        .transition(.scale(scale: 0.9).combined(with: .opacity))
      }
      ForEach(placements) { placement in
        catalog.view(for: placement.widgetID, size: placement.size)
          .frame(width: WidgetMetrics.frame(placement.size).width, height: WidgetMetrics.cell)
      }
      if placements.isEmpty { addTile }
    }
  }

  private var addTile: some View {
    Button {
      model.board.showsLibrary = true
    } label: {
      Image(systemName: "plus")
        .font(.system(size: 26, weight: .semibold))
        .frame(width: WidgetMetrics.cell, height: WidgetMetrics.cell)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: WidgetMetrics.radius, style: .continuous))
    }
    .buttonStyle(.plain)
    .help(Text("Add widget"))
    .accessibilityLabel(Text("Add widget"))
  }

  private var editor: some View {
    VStack(spacing: TopStripModel.padding) {
      if model.board.showsLibrary {
        WidgetLibraryList(model: model.board, catalog: catalog)
          .frame(width: TopStripModel.gridWidth, height: TopStripModel.libraryHeight)
      } else {
        WidgetPageGrid(placements: model.board.grid.pages.first ?? [], model: model.board, catalog: catalog)
          .frame(width: TopStripModel.gridWidth, height: WidgetMetrics.cell)
      }
      WidgetBoardFooter(model: model.board)
    }
  }
}

/// "Timer finished" with Repeat and Stop, at the head of the strip.
private struct TimerFinishedCard: View {
  let duration: TimeInterval
  let repeatTimer: () -> Void
  let dismiss: () -> Void

  var body: some View {
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        Label("Done", systemImage: "timer").font(.system(size: 11, weight: .semibold)).foregroundStyle(.orange)
        Text(Duration.seconds(duration), format: .time(pattern: .minuteSecond))
          .font(.system(size: 24, weight: .semibold, design: .rounded))
          .monospacedDigit()
          .foregroundStyle(.orange)
      }
      Spacer(minLength: 0)
      VStack(spacing: 6) {
        button("arrow.clockwise", label: "Repeat", fill: .orange, action: repeatTimer)
        button("xmark", label: "Stop", fill: .white.opacity(0.14), action: dismiss)
      }
    }
    .modifier(WidgetSurface())
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("Timer finished"))
  }

  private func button(_ symbol: String, label: LocalizedStringKey, fill: Color, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 11, weight: .bold))
        .foregroundStyle(.white)
        .frame(width: 26, height: 26)
        .background(fill, in: Circle())
    }
    .buttonStyle(.plain)
    .help(Text(label))
    .accessibilityLabel(Text(label))
  }
}
