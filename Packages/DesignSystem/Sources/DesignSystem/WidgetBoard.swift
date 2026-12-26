// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import ModuleKit
import Observation
import SwiftUI

/// A grid of widgets the user edits in place: shared by the edge islands and
/// the notch (DESIGN.md §2.1.2). Pure state; the island that shows it saves
/// the layout through `onChange`.
@MainActor
@Observable
public final class WidgetBoardModel {
  public private(set) var grid: WidgetGrid
  public var page: Int? = 0
  public var isEditing = false {
    // Undo covers one editing session: "Done" closes it, and drops a page left empty.
    didSet { if !isEditing, oldValue { finishEditing() } }
  }
  public var showsLibrary = false
  /// The page whose name is being typed.
  public var renamedPage: Int?
  @ObservationIgnored public var onChange: ((WidgetGrid) -> Void)?
  /// "Settings…" in the edit button's right-click menu: the host module's page of
  /// Tsukumo's Settings (Swivora's gear). Nil leaves the menu out.
  @ObservationIgnored public var openSettings: (() -> Void)?
  /// Layouts before each change made while editing, for ⌘Z.
  private var undoStack: [WidgetGrid] = []
  private static let undoLimit = 50

  public var canUndo: Bool { !undoStack.isEmpty }

  public func undo() {
    guard let previous = undoStack.popLast() else { return }
    grid = previous
    page = min(page ?? 0, grid.pages.count - 1)
    onChange?(grid)
  }

  /// Applies a change made on a copy, remembering the layout before it.
  func commit(_ changed: WidgetGrid) {
    guard changed != grid else { return }
    undoStack.append(grid)
    if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
    grid = changed
    onChange?(grid)
  }

  public init(grid: WidgetGrid) {
    self.grid = grid
  }

  /// Controls laid out as the strip's and the notch's, or as Swivora's edge islands.
  public var chrome = WidgetBoardChrome.compact

  /// A page's title, at the top left of an edge island (Swivora's "Overview").
  @ObservationIgnored public var pageTitle: (Int) -> String? = { _ in nil }

  private func finishEditing() {
    undoStack.removeAll()
    renamedPage = nil
    var trimmed = grid
    trimmed.dropEmptyPages()
    guard trimmed != grid else { return }
    let shown = currentPage
    grid = trimmed
    page = min(shown, grid.pages.count - 1)
    onChange?(grid)
  }

  /// `true` while the island must not hide or close by itself.
  public var isBusy: Bool { isEditing || showsLibrary }

  /// Whether a widget's module is on. The edge islands set it from the catalog; left as
  /// it is, every page shows.
  @ObservationIgnored public var isAvailable: (String) -> Bool = { _ in true }

  /// Pages shown: every one while editing; otherwise not the pages whose widgets all
  /// belong to modules that are off, which would be blank.
  public var shownPages: [Int] {
    guard !isEditing else { return Array(grid.pages.indices) }
    return WidgetPageCompaction.shownPages(grid.pages, isAvailable: isAvailable)
  }

  /// Page shown, clamped to the existing ones; a page that is not shown gives the next
  /// one that is.
  public var currentPage: Int {
    let clamped = min(max(page ?? 0, 0), grid.pages.count - 1)
    let shown = shownPages
    guard !shown.contains(clamped) else { return clamped }
    return shown.first { $0 > clamped } ?? shown.last ?? clamped
  }

  /// Most pages the board may have: the Dock strip is a single row on one page.
  public var maxPages = Int.max

  /// First size of the widget, its default first, that the board has room for.
  public func fittingSize(for descriptor: WidgetDescriptor) -> WidgetSize? {
    descriptor.sizes.first { size in
      size.columns <= grid.columns && size.rows <= grid.rows
        && (grid.pages.indices.contains { grid.firstFreeSlot(for: size, page: $0) != nil }
          || grid.pages.count < maxPages)
    }
  }

  /// The widget has a size that fits this board's grid at all.
  public func accepts(_ descriptor: WidgetDescriptor) -> Bool {
    descriptor.sizes.contains { $0.columns <= grid.columns && $0.rows <= grid.rows }
  }

  public func add(_ descriptor: WidgetDescriptor) {
    var changed = grid
    // On the page in view when it has room: a widget added to a new page lands there.
    guard let size = fittingSize(for: descriptor),
      let placement = changed.add(descriptor.id, size: size, preferring: currentPage)
    else { return }
    // Editing first: the addition belongs to the session ⌘Z undoes.
    showsLibrary = false
    isEditing = true
    commit(changed)
    page = grid.pages.firstIndex { $0.contains(placement) }
  }

  /// Appends a page holding these widgets and shows it (Settings → Islands → "Add
  /// Overview Page"). Empty pages are dropped first; nothing happens at `maxPages`.
  public func appendPage(_ placements: [WidgetPlacement]) {
    var changed = grid
    changed.dropEmptyPages()
    changed.insertPage(placements, at: changed.pages.count)
    guard !placements.isEmpty, changed.pages.count <= maxPages else { return }
    commit(changed)
    page = changed.pages.count - 1
  }

  /// Swivora's "+": an empty page, shown in edit mode for the library to fill. "Done"
  /// drops it if it stays empty; nothing happens at `maxPages`.
  public func addPage() {
    showsLibrary = false
    var changed = grid
    changed.appendEmptyPage()
    guard changed.pages.count <= maxPages else { return }
    isEditing = true
    commit(changed)
    page = grid.pages.count - 1
  }

  public var canAddPage: Bool { grid.endsWithEmptyPage || grid.pages.count < maxPages }

  public func remove(_ placement: WidgetPlacement) {
    var changed = grid
    changed.remove(placement.id)
    commit(changed)
    page = min(page ?? 0, grid.pages.count - 1)
  }

  /// Next allowed size that fits where the widget is; nothing if none does.
  public func cycleSize(_ placement: WidgetPlacement, allowed: [WidgetSize]) {
    guard let start = allowed.firstIndex(of: placement.size) else { return }
    for step in 1..<max(allowed.count, 1) {
      var changed = grid
      if changed.resize(placement.id, to: allowed[(start + step) % allowed.count]) {
        commit(changed)
        return
      }
    }
  }

  /// Drops a dragged widget on a cell, possibly on the previous or next page
  /// (`pageOffset`); same-size widgets swap. The view shows the result.
  public func drop(_ placement: WidgetPlacement, column: Int, row: Int, pageOffset: Int) {
    guard let current = grid.pages.firstIndex(where: { $0.contains { $0.id == placement.id } }) else { return }
    let page = min(max(current + pageOffset, 0), grid.pages.count, maxPages - 1)
    var changed = grid
    guard changed.moveOrSwap(placement.id, toColumn: column, row: row, page: page) else { return }
    commit(changed)
    self.page = grid.pages.firstIndex { $0.contains { $0.id == placement.id } }
  }

  public static let step = WidgetMetrics.cell + WidgetMetrics.gap

  /// Where a dragged widget lands: a cell, on this page or the previous/next one.
  public struct DropTarget: Equatable, Sendable {
    public var column: Int
    public var row: Int
    public var pageOffset: Int

    public init(column: Int, row: Int, pageOffset: Int) {
      self.column = column
      self.row = row
      self.pageOffset = pageOffset
    }
  }

  /// Nearest cell for a drag; past the side of the grid it goes to the next or previous page.
  public static func dropTarget(for placement: WidgetPlacement, translation: CGSize, columns: Int, rows: Int)
    -> DropTarget
  {
    let column = Int(((CGFloat(placement.column) * step + translation.width) / step).rounded())
    let row = Int(((CGFloat(placement.row) * step + translation.height) / step).rounded())
    let clampedRow = min(max(row, 0), rows - placement.size.rows)
    if column >= columns, translation.width > step / 2 {
      return DropTarget(column: 0, row: clampedRow, pageOffset: 1)
    }
    if column < 0, translation.width < -step / 2 {
      return DropTarget(column: columns - placement.size.columns, row: clampedRow, pageOffset: -1)
    }
    return DropTarget(column: min(max(column, 0), columns - placement.size.columns), row: clampedRow, pageOffset: 0)
  }

  public func isPlaced(_ id: String) -> Bool { grid.pages.contains { $0.contains { $0.widgetID == id } } }

  /// Already on the page in view: the library offers a widget once for each page.
  public func isOnCurrentPage(_ id: String) -> Bool { grid.pages[currentPage].contains { $0.widgetID == id } }
}

/// Where a page's widgets show out of edit mode. A widget whose module is off keeps its
/// place in the layout but is not drawn; rows that only such widgets held close up, so
/// the ones below move up instead of leaving a hole (the right island with Monitor off
/// showed the Timer, three empty rows, then the Clock). Rows the user left empty stay,
/// and a page of such widgets alone is skipped. Pure, so it is tested.
enum WidgetPageCompaction {
  /// Pages that have something to show: an available widget, or nothing at all (an
  /// empty page invites to add widgets). At least the first page.
  static func shownPages(_ pages: [[WidgetPlacement]], isAvailable: (String) -> Bool) -> [Int] {
    let shown = pages.indices.filter { index in
      pages[index].isEmpty || pages[index].contains { isAvailable($0.widgetID) }
    }
    return shown.isEmpty ? [0] : shown
  }

  /// The row each available widget shows at, by placement id.
  static func rows(of placements: [WidgetPlacement], isAvailable: (String) -> Bool) -> [UUID: Int] {
    let available = placements.filter { isAvailable($0.widgetID) }
    guard available.count < placements.count else {
      return Dictionary(uniqueKeysWithValues: placements.map { ($0.id, $0.row) })
    }
    let covers = { (placement: WidgetPlacement, row: Int) in
      placement.row <= row && row < placement.row + placement.size.rows
    }
    let lastRow = placements.map { $0.row + $0.size.rows }.max() ?? 0
    let closed = Set(
      (0..<lastRow).filter { row in
        !available.contains { covers($0, row) } && placements.contains { covers($0, row) }
      })
    return Dictionary(
      uniqueKeysWithValues: available.map { placement in
        (placement.id, placement.row - closed.filter { $0 < placement.row }.count)
      })
  }
}

/// One page of a board: the widgets, and in edit mode drag to move, "−" and resize.
public struct WidgetPageGrid: View {
  let placements: [WidgetPlacement]
  let model: WidgetBoardModel
  let catalog: WidgetCatalog
  @State private var dragged: UUID?
  @State private var translation: CGSize = .zero

  public init(placements: [WidgetPlacement], model: WidgetBoardModel, catalog: WidgetCatalog) {
    self.placements = placements
    self.model = model
    self.catalog = catalog
  }

  public var body: some View {
    // Out of edit mode, rows left empty by widgets of a module that is off close up.
    let rows =
      model.isEditing
      ? [:] : WidgetPageCompaction.rows(of: placements) { catalog.descriptor($0) != nil }
    ZStack(alignment: .topLeading) {
      ForEach(placements) { placement in
        let isDragged = dragged == placement.id
        tile(placement)
          .frame(width: WidgetMetrics.frame(placement.size).width, height: WidgetMetrics.frame(placement.size).height)
          // Tiles are translucent: while lifted, an opaque base keeps the ones below from showing through.
          .background {
            if isDragged {
              RoundedRectangle(cornerRadius: WidgetMetrics.radius, style: .continuous).fill(Color(white: 0.1))
            }
          }
          // Before `offset`: the hit area must move with the tile. In edit mode the
          // content ignores clicks, so the tile shape takes the drag.
          .contentShape(RoundedRectangle(cornerRadius: WidgetMetrics.radius, style: .continuous))
          .gesture(model.isEditing ? moveGesture(placement) : nil)
          .scaleEffect(isDragged ? 1.05 : 1)
          .shadow(color: .black.opacity(isDragged ? 0.5 : 0), radius: 10, y: 4)
          .offset(
            x: CGFloat(placement.column) * WidgetBoardModel.step + (isDragged ? translation.width : 0),
            y: CGFloat(rows[placement.id] ?? placement.row) * WidgetBoardModel.step
              + (isDragged ? translation.height : 0)
          )
          .zIndex(isDragged ? 1 : 0)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .coordinateSpace(.named(Self.space))
    .overlay {
      if placements.isEmpty {
        VStack(spacing: 6) {
          Image(systemName: "plus.square.dashed").font(.system(size: 26, weight: .light))
          Text(model.chrome == .island ? "Add widgets from the Library" : "Add widgets with +").font(.caption)
        }
        .foregroundStyle(.secondary)
      }
    }
    .animation(.snappy(duration: 0.3), value: placements)
  }

  private static let space = "edgeIslandPage"

  /// In edit mode a widget follows the pointer and snaps to the nearest cell.
  /// Measured in the page's space: the tile itself moves with the pointer, so in
  /// its own space the translation would fall back towards zero.
  private func moveGesture(_ placement: WidgetPlacement) -> some Gesture {
    DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.space))
      .onChanged { value in
        dragged = placement.id
        translation = value.translation
      }
      .onEnded { value in
        let target = WidgetBoardModel.dropTarget(
          for: placement, translation: value.translation, columns: model.grid.columns, rows: model.grid.rows)
        withAnimation(.snappy(duration: 0.28)) {
          model.drop(placement, column: target.column, row: target.row, pageOffset: target.pageOffset)
          dragged = nil
          translation = .zero
        }
      }
  }

  @ViewBuilder private func tile(_ placement: WidgetPlacement) -> some View {
    let descriptor = catalog.descriptor(placement.widgetID)
    let content = catalog.view(for: placement.widgetID, size: placement.size)
    if model.isEditing {
      Group {
        if let content { content.allowsHitTesting(false) } else { unavailable }
      }
      .overlay(alignment: .topLeading) {
        badge("minus", tint: .red, label: "Remove") { model.remove(placement) }
      }
      .overlay(alignment: .topTrailing) {
        if let descriptor, descriptor.sizes.count > 1 {
          badge("arrow.up.left.and.arrow.down.right", tint: .gray, label: "Change size") {
            model.cycleSize(placement, allowed: descriptor.sizes)
          }
        }
      }
    } else if let content {
      content
    }
  }

  /// A widget whose module is off: kept in the layout, shown only while editing.
  private var unavailable: some View {
    WidgetTile(symbol: "puzzlepiece.extension", title: Text("Unavailable"), tint: .gray) {
      Text("Turn its module on").font(.caption2).foregroundStyle(.secondary)
    }
    .opacity(0.6)
  }

  private func badge(_ symbol: String, tint: Color, label: LocalizedStringKey, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 9, weight: .bold))
        .foregroundStyle(.white)
        .frame(width: 18, height: 18)
        .background(tint, in: Circle())
    }
    .buttonStyle(.plain)
    .help(Text(label))
    .accessibilityLabel(Text(label))
    // Inside the corner: on the screen side a badge outside would be cut off.
    .padding(4)
  }
}

/// The catalog: tap a widget to add it to the board.
public struct WidgetLibraryList: View {
  let model: WidgetBoardModel
  let catalog: WidgetCatalog

  public init(model: WidgetBoardModel, catalog: WidgetCatalog) {
    self.model = model
    self.catalog = catalog
  }

  public var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 6) {
        Text("Widgets").font(.headline).padding(.bottom, 2)
        if let create = catalog.create {
          Button {
            model.showsLibrary = false
            create()
          } label: {
            Label("Create with Claude", systemImage: "sparkles")
              .font(.callout.weight(.medium))
              .frame(maxWidth: .infinity, minHeight: 28)
              .background(.white.opacity(0.1), in: Capsule())
              .contentShape(Capsule())
          }
          .buttonStyle(.plain)
          .padding(.bottom, 4)
        }
        ForEach(catalog.descriptors.filter(model.accepts)) { descriptor in
          let placed = model.isOnCurrentPage(descriptor.id)
          Button {
            model.add(descriptor)
          } label: {
            HStack(spacing: 8) {
              Image(systemName: descriptor.symbol)
                .frame(width: 26, height: 26)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
              VStack(alignment: .leading, spacing: 0) {
                Text(LocalizedStringKey(descriptor.nameKey)).font(.callout.weight(.medium))
                Text(verbatim: descriptor.sizes.map(\.description).joined(separator: " · "))
                  .font(.caption2).foregroundStyle(.secondary)
              }
              Spacer()
              Image(systemName: placed ? "checkmark.circle.fill" : "plus.circle.fill")
                .foregroundStyle(placed ? .secondary : Color.accentColor)
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .disabled(placed || model.fittingSize(for: descriptor) == nil)
        }
        if catalog.descriptors.isEmpty {
          Text("Turn on Monitor or other modules to get their widgets.")
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
    .scrollIndicators(.never)
  }
}
