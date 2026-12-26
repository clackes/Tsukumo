// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Observation
import SwiftUI

/// Size of a widget in grid cells (DESIGN.md §2.1.2).
public struct WidgetSize: Hashable, Codable, Sendable, CustomStringConvertible {
  public let columns: Int
  public let rows: Int

  public init(columns: Int, rows: Int) {
    self.columns = max(1, columns)
    self.rows = max(1, rows)
  }

  public static let small = WidgetSize(columns: 1, rows: 1)
  public static let wide = WidgetSize(columns: 2, rows: 1)
  public static let large = WidgetSize(columns: 2, rows: 2)
  public static let extraWide = WidgetSize(columns: 4, rows: 2)

  public var description: String { "\(columns)×\(rows)" }
}

/// A Tsukumo widget: constant data, readable without building any view.
public struct WidgetDescriptor: Sendable, Identifiable, Hashable {
  /// Stable key, saved in layouts, e.g. `"monitor.cpu"`.
  public let id: String
  /// Key in the String Catalog; the UI resolves it.
  public let nameKey: String
  public let symbol: String
  /// Allowed sizes, the first is the default.
  public let sizes: [WidgetSize]
  /// Module that owns it: with the module off the widget does not exist.
  public let moduleID: String

  public init(id: String, nameKey: String, symbol: String, sizes: [WidgetSize], moduleID: String) {
    precondition(!sizes.isEmpty, "A widget needs at least one size")
    self.id = id
    self.nameKey = nameKey
    self.symbol = symbol
    self.sizes = sizes
    self.moduleID = moduleID
  }

  public var defaultSize: WidgetSize { sizes[0] }
}

/// All widgets offered by the modules that are on. A module registers its
/// widgets in `start()` through its `ResourceBag`, so they disappear with it and a
/// module that is off costs nothing. Views are built only when an island shows them.
@MainActor
@Observable
public final class WidgetCatalog {
  private struct Entry {
    let key: UInt64
    let descriptor: WidgetDescriptor
    let make: @MainActor (WidgetSize) -> AnyView
  }

  /// Registrations by id, fallbacks first, then oldest first: the last one is in use.
  private var entries: [String: [Entry]] = [:]
  private var nextKey: UInt64 = 0
  /// "Create with Claude" at the top of every library (DESIGN.md §2.1.14); nil leaves it out.
  public var create: (@MainActor () -> Void)?

  public init() {}

  /// Widgets available now, in a stable order.
  public var descriptors: [WidgetDescriptor] {
    entries.values.compactMap(\.last?.descriptor).sorted { $0.id < $1.id }
  }

  public func descriptor(_ id: String) -> WidgetDescriptor? { entries[id]?.last?.descriptor }

  /// Registers a widget until `resources` closes. Two modules may register the same id
  /// (Islands offers Now Playing, `island.media`, also with the Island module off): the
  /// latest registration is used, and when it goes the earlier one is back, so layouts
  /// that hold the id keep working whichever module is on. A `fallback` stands in for
  /// another module's widget: it is used only while no other registration is there,
  /// whichever module started first.
  @discardableResult
  public func register<Content: View>(
    _ descriptor: WidgetDescriptor,
    in resources: ResourceBag,
    fallback: Bool = false,
    @ViewBuilder content: @escaping @MainActor (WidgetSize) -> Content
  ) -> ResourceBag.Token {
    nextKey += 1
    let key = nextKey
    let id = descriptor.id
    let entry = Entry(key: key, descriptor: descriptor) { AnyView(content($0)) }
    if fallback {
      entries[id, default: []].insert(entry, at: 0)
    } else {
      entries[id, default: []].append(entry)
    }
    return resources.add(.widget) { [weak self] in self?.unregister(id, key: key) }
  }

  /// The widget's view, or `nil` if its module is off or the size is not allowed.
  public func view(for id: String, size: WidgetSize) -> AnyView? {
    guard let entry = entries[id]?.last, entry.descriptor.sizes.contains(size) else { return nil }
    return entry.make(size)
  }

  private func unregister(_ id: String, key: UInt64) {
    entries[id]?.removeAll { $0.key == key }
    if entries[id]?.isEmpty == true { entries[id] = nil }
  }
}
