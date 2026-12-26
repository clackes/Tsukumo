// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// A widget placed on a page.
public struct WidgetPlacement: Codable, Hashable, Sendable, Identifiable {
  public var id: UUID
  public var widgetID: String
  public var column: Int
  public var row: Int
  public var size: WidgetSize

  public init(id: UUID = UUID(), widgetID: String, column: Int, row: Int, size: WidgetSize) {
    self.id = id
    self.widgetID = widgetID
    self.column = column
    self.row = row
    self.size = size
  }

  func cells() -> Set<Cell> {
    var result = Set<Cell>()
    for dx in 0..<size.columns {
      for dy in 0..<size.rows { result.insert(Cell(column: column + dx, row: row + dy)) }
    }
    return result
  }
}

struct Cell: Hashable {
  let column: Int
  let row: Int
}

/// Layout of one island: pages of a fixed-size grid (DESIGN.md §2.1.2).
/// Pure value type: every change keeps the invariants (inside the grid, no
/// overlaps, at least one page) or is refused.
public struct WidgetGrid: Codable, Hashable, Sendable {
  public let columns: Int
  public let rows: Int
  public private(set) var pages: [[WidgetPlacement]]
  /// What the user calls each page, as many as the pages; empty for one without a name.
  public private(set) var names: [String]
  /// Longer names are cut: an island is about twenty letters wide.
  public static let nameLimit = 30

  public init(columns: Int, rows: Int, pages: [[WidgetPlacement]] = [[]], names: [String] = []) {
    self.columns = max(1, columns)
    self.rows = max(1, rows)
    let pages = pages.isEmpty ? [[]] : pages
    self.pages = pages
    self.names = pages.indices.map { names.indices.contains($0) ? Self.cleaned(names[$0]) : "" }
  }

  /// Saved layouts go through the same rules: a layout stored with no pages (edited by
  /// hand, or damaged) still has one, so the boards never look up a page that is not there.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      columns: try container.decode(Int.self, forKey: .columns), rows: try container.decode(Int.self, forKey: .rows),
      pages: try container.decode([[WidgetPlacement]].self, forKey: .pages),
      names: (try? container.decodeIfPresent([String].self, forKey: .names)) ?? [])
  }

  /// `true` if `size` fits at the position on `page` without covering others.
  public func canPlace(_ size: WidgetSize, column: Int, row: Int, page: Int, ignoring id: UUID? = nil) -> Bool {
    guard pages.indices.contains(page), column >= 0, row >= 0,
      column + size.columns <= columns, row + size.rows <= rows
    else { return false }
    let candidate = WidgetPlacement(widgetID: "", column: column, row: row, size: size).cells()
    return pages[page].allSatisfy { $0.id == id || $0.cells().isDisjoint(with: candidate) }
  }

  /// First free position (row by row) for `size` on `page`.
  public func firstFreeSlot(for size: WidgetSize, page: Int, ignoring id: UUID? = nil) -> (column: Int, row: Int)? {
    for row in 0..<rows {
      for column in 0..<columns where canPlace(size, column: column, row: row, page: page, ignoring: id) {
        return (column, row)
      }
    }
    return nil
  }

  /// Adds a widget on the page asked for if it has room, otherwise on the first page
  /// with room, or on a new page.
  @discardableResult
  public mutating func add(_ widgetID: String, size: WidgetSize, preferring preferred: Int? = nil)
    -> WidgetPlacement?
  {
    guard size.columns <= columns, size.rows <= rows else { return nil }
    let order = preferred.map { page in [page] + pages.indices.filter { $0 != page } } ?? Array(pages.indices)
    for page in order where pages.indices.contains(page) {
      if let slot = firstFreeSlot(for: size, page: page) {
        let placement = WidgetPlacement(widgetID: widgetID, column: slot.column, row: slot.row, size: size)
        pages[page].append(placement)
        return placement
      }
    }
    let placement = WidgetPlacement(widgetID: widgetID, column: 0, row: 0, size: size)
    append([placement])
    return placement
  }

  /// Moves a widget, also to another page (an index equal to `pages.count` creates a page).
  @discardableResult
  public mutating func move(_ id: UUID, toColumn column: Int, row: Int, page: Int) -> Bool {
    guard let (from, index) = locate(id) else { return false }
    var placement = pages[from][index]
    let appends = page == pages.count
    if appends { append([]) }
    guard canPlace(placement.size, column: column, row: row, page: page, ignoring: id) else {
      if appends { drop(page) }
      return false
    }
    pages[from].remove(at: index)
    placement.column = column
    placement.row = row
    pages[page].append(placement)
    // The page the widget left goes if that emptied it, unless it has a name; a page the
    // user added and has not filled yet stays until editing ends.
    if isBlank(from) { drop(from) }
    return true
  }

  /// Moves a widget to a cell; if a widget of the same size sits exactly there,
  /// the two swap places. `false` if neither is possible.
  @discardableResult
  public mutating func moveOrSwap(_ id: UUID, toColumn column: Int, row: Int, page: Int) -> Bool {
    if move(id, toColumn: column, row: row, page: page) { return true }
    guard let (from, index) = locate(id), pages.indices.contains(page),
      let otherIndex = pages[page].firstIndex(where: { $0.id != id && $0.column == column && $0.row == row }),
      pages[page][otherIndex].size == pages[from][index].size
    else { return false }
    let mine = pages[from][index]
    let other = pages[page][otherIndex]
    // Same size: each takes the other's slot.
    pages[from][index] = WidgetPlacement(
      id: other.id, widgetID: other.widgetID, column: mine.column, row: mine.row, size: other.size)
    pages[page][otherIndex] = WidgetPlacement(
      id: mine.id, widgetID: mine.widgetID, column: other.column, row: other.row, size: mine.size)
    return true
  }

  /// The placement covering a cell, if any.
  public func placement(atColumn column: Int, row: Int, page: Int) -> WidgetPlacement? {
    guard pages.indices.contains(page) else { return nil }
    return pages[page].first { $0.cells().contains(Cell(column: column, row: row)) }
  }

  /// Changes size in place; refused if it does not fit there.
  @discardableResult
  public mutating func resize(_ id: UUID, to size: WidgetSize) -> Bool {
    guard let (page, index) = locate(id) else { return false }
    let placement = pages[page][index]
    guard canPlace(size, column: placement.column, row: placement.row, page: page, ignoring: id) else { return false }
    pages[page][index].size = size
    return true
  }

  public mutating func remove(_ id: UUID) {
    guard let (page, index) = locate(id) else { return }
    pages[page].remove(at: index)
    if isBlank(page), pages.count > 1 { drop(page) }
  }

  private func locate(_ id: UUID) -> (Int, Int)? {
    for page in pages.indices {
      if let index = pages[page].firstIndex(where: { $0.id == id }) { return (page, index) }
    }
    return nil
  }

}

/// The pages themselves. One with a name is the user's: it stays even when empty.
extension WidgetGrid {
  static func cleaned(_ name: String) -> String {
    String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(nameLimit))
  }

  private func isBlank(_ page: Int) -> Bool { pages[page].isEmpty && names[page].isEmpty }

  private mutating func append(_ placements: [WidgetPlacement]) {
    pages.append(placements)
    names.append("")
  }

  private mutating func drop(_ page: Int) {
    pages.remove(at: page)
    names.remove(at: page)
  }

  public var endsWithEmptyPage: Bool { isBlank(pages.count - 1) }

  /// Appends an empty page for the user to fill, unless the last one is already empty.
  public mutating func appendEmptyPage() {
    if !endsWithEmptyPage { append([]) }
  }

  /// Drops the pages left empty; one stays.
  public mutating func dropEmptyPages() {
    for page in pages.indices.reversed() where isBlank(page) && pages.count > 1 { drop(page) }
  }

  /// Puts a page before the one at `index`, or last; it takes the place of a lone empty one.
  public mutating func insertPage(_ placements: [WidgetPlacement], at index: Int) {
    if pages.count == 1, isBlank(0) {
      pages = [placements]
      return
    }
    let index = min(max(index, 0), pages.count)
    pages.insert(placements, at: index)
    names.insert("", at: index)
  }

  public mutating func renamePage(_ page: Int, to name: String) {
    guard names.indices.contains(page) else { return }
    names[page] = Self.cleaned(name)
  }

  public mutating func movePage(_ page: Int, to index: Int) {
    guard pages.indices.contains(page), pages.indices.contains(index) else { return }
    pages.insert(pages.remove(at: page), at: index)
    names.insert(names.remove(at: page), at: index)
  }

  /// Removes a page with its widgets; the last one left is only emptied.
  public mutating func removePage(_ page: Int) {
    guard pages.indices.contains(page) else { return }
    drop(page)
    if pages.isEmpty { append([]) }
  }
}
