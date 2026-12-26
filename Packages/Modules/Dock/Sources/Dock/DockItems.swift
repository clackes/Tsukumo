// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DockSystem
import Foundation

/// One entry of the saved dock (`DockModel`, DESIGN.md §2.2.3). `runningApps` stands
/// for every running app that is not pinned, so the user places that group like any
/// other item, as in DockFix.
enum DockItem: Codable, Equatable, Hashable, Sendable {
  /// A pinned app, by bundle identifier.
  case app(String)
  case runningApps
  case divider
  case trash
  /// A widget of the shared catalog, one tile tall and `columns` icons wide (phase 2).
  case widget(id: String, columns: Int)
  /// A folder, opened as a grid above its tile (phase 3).
  case folder(path: String)
  /// Empty room `width` icons long, as DockFix's spacer. The identifier tells two
  /// spacers of the same width apart.
  case spacer(id: String, width: Double)
  /// A web page, opened in the default browser: DockFix's website shortcut. Its
  /// tile shows a monogram drawn here, since Tsukumo never fetches a favicon.
  case link(url: String, title: String)
  /// A single file, opened with its app: DockFix's file item.
  case file(path: String)
  /// Apps chosen by the user on one tile, opened as a grid: DockFix's app folder.
  case appFolder(id: String, name: String, apps: [String])
}

extension DockItem {
  var widgetID: String? {
    if case .widget(let id, _) = self { return id }
    return nil
  }

  var spacerID: String? {
    if case .spacer(let id, _) = self { return id }
    return nil
  }

  /// The widths a spacer's menu offers, in icons. A width from elsewhere (DockFix's
  /// 0.4) is kept as it is.
  static let spacerWidths: [Double] = [0.25, 0.5, 1, 2]
  static let newSpacerWidth = 0.5
  /// The narrowest and widest spacer drawn, in icons.
  static let spacerRange = 0.1...4.0

  /// A new spacer, `width` icons long.
  static func newSpacer(width: Double = newSpacerWidth) -> DockItem {
    .spacer(id: UUID().uuidString, width: width)
  }
}

/// A running app as the dock needs it.
struct RunningApp: Equatable, Sendable {
  var bundleID: String
  var name: String
  var isFinishedLaunching = true
  /// In front, and hidden with ⌘H: known only while the dock marks them.
  var isActive = false
  var isHidden = false
  /// Every window of the app is minimised: known only while the dock marks such apps.
  var isMinimized = false
}

/// One tile on the bar, after the saved items have been expanded.
struct DockTile: Equatable, Identifiable, Sendable {
  enum Kind: Equatable, Sendable {
    case app(bundleID: String)
    case trash
    case divider
    case widget(id: String, columns: Int)
    case folder(path: String)
    /// A window minimised into Apple's hidden Dock, beside the Trash (phase 4).
    case window(id: String, bundleID: String?)
    case spacer(id: String, width: Double)
    /// An open disk image, beside the Trash (DockFix's "Show open disk images").
    case diskImage(path: String)
    case link(url: String)
    case file(path: String)
    case appFolder(id: String, apps: [String])
  }

  let id: String
  let kind: Kind
  var name: String
  var isRunning = false
  var isPinned = false
  /// The app's badge, read from Apple's hidden Dock (phase 4).
  var badge: String?
  /// The saved item the tile comes from; for a running app that is not kept, the
  /// running-apps group.
  var itemIndex = 0
  /// The app in front, and an app hidden with ⌘H, when the dock marks them (DockFix's
  /// "distinguish frontmost" and "distinguish hidden").
  var isFrontmost = false
  var isAppHidden = false
  /// An app with every window minimised, when the dock marks them (DockFix's
  /// "distinguish minimized").
  var isAppMinimized = false
  /// The icon's opacity and whether it is drawn in grey (a hidden or minimised app's,
  /// when marked).
  var iconOpacity = 1.0
  var iconIsGray = false

  var isDivider: Bool { kind == .divider }
  var isSpacer: Bool {
    if case .spacer = kind { return true }
    return false
  }
  var bundleID: String? {
    if case .app(let bundleID) = kind { return bundleID }
    return nil
  }
  var widgetID: String? {
    if case .widget(let id, _) = kind { return id }
    return nil
  }

  /// How much room the tile takes along the bar.
  var shape: TileShape {
    switch kind {
    case .divider: .divider
    case .widget(_, let columns): .tile(columns: columns)
    case .spacer(_, let width): .spacer(width: width)
    case .app, .trash, .folder, .window, .diskImage, .link, .file, .appFolder: .app
    }
  }

  var isDiskImage: Bool {
    if case .diskImage = kind { return true }
    return false
  }

  var folderPath: String? {
    if case .folder(let path) = kind { return path }
    return nil
  }
}

enum DockItems {
  static let finder = "com.apple.finder"

  /// A new dock: Finder, the apps pinned in Apple's Dock, then the running apps and
  /// the Trash between dividers.
  static func defaults(pinned: [String]) -> [DockItem] {
    var items: [DockItem] = [.app(finder)]
    var seen: Set<String> = [finder]
    for bundleID in pinned where seen.insert(bundleID).inserted {
      items.append(.app(bundleID))
    }
    return items + [.divider, .runningApps, .divider, .trash]
  }

  /// The apps pinned in Apple's Dock (`persistent-apps`), read only, in order.
  static func pinnedBundleIDs(from preferences: DockPreferences) -> [String] {
    preferences.synchronize()
    guard let tiles = preferences.value("persistent-apps") as? [[String: Any]] else { return [] }
    return tiles.compactMap { tile in
      (tile["tile-data"] as? [String: Any])?["bundle-identifier"] as? String
    }
  }

  /// "Keep in Dock": the app joins the pinned apps at the end of the first run of apps.
  static func pinning(_ bundleID: String, in items: [DockItem]) -> [DockItem] {
    guard !items.contains(.app(bundleID)) else { return items }
    var items = items
    let index =
      items.firstIndex { item in
        if case .app = item { return false }
        return true
      } ?? items.endIndex
    items.insert(.app(bundleID), at: index)
    return items
  }

  /// "Never Show in Dock" (DockFix's Hidden Apps): the app joins the hidden ones and,
  /// if it was kept, leaves the dock. Nothing is quit. Finder always stays.
  static func hiding(_ bundleID: String, items: [DockItem], hidden: [String]) -> (
    items: [DockItem], hidden: [String]
  ) {
    guard bundleID != finder else { return (items, hidden) }
    return (unpinning(bundleID, in: items), hidden.contains(bundleID) ? hidden : hidden + [bundleID])
  }

  /// "Remove from Dock". Finder always stays.
  static func unpinning(_ bundleID: String, in items: [DockItem]) -> [DockItem] {
    guard bundleID != finder else { return items }
    return items.filter { $0 != .app(bundleID) }
  }

  /// The tiles the bar shows. Pinned apps that are not installed any more, and widgets
  /// that cannot be shown (`widget` answers nil: module off, or no size that fits the
  /// edge), are left out; dividers at either end or next to another divider are
  /// dropped, so an empty group leaves a single divider. `widget` gives a widget's
  /// name and the width it is drawn at. Apps carry their `badges`; the `minimized`
  /// windows sit in their own group just before the Trash, as in Apple's Dock.
  static func tiles(
    items: [DockItem], running: [RunningApp], hidden: Set<String> = [], installedName: (String) -> String?,
    widget: (_ id: String, _ columns: Int) -> (name: String, columns: Int)? = { _, _ in nil },
    folderName: (_ path: String) -> String? = { _ in nil }, badges: [String: String] = [:],
    minimized: [MinimizedWindow] = [], marks: DockAppMarks = DockAppMarks(), diskImages: [DiskImage] = []
  ) -> [DockTile] {
    let pinned = Set(
      items.compactMap { item -> String? in
        if case .app(let bundleID) = item { return bundleID }
        return nil
      })
    let runningByID = Dictionary(running.map { ($0.bundleID, $0) }) { first, _ in first }
    var tiles: [DockTile] = []
    for (index, item) in items.enumerated() {
      switch item {
      case .app(let bundleID):
        guard let name = runningByID[bundleID]?.name ?? installedName(bundleID) else { continue }
        tiles.append(
          marks.apply(
            to: DockTile(
              id: "app:" + bundleID, kind: .app(bundleID: bundleID), name: name,
              isRunning: runningByID[bundleID] != nil, isPinned: true, badge: badges[bundleID], itemIndex: index),
            app: runningByID[bundleID]))
      case .runningApps:
        for app in running where !pinned.contains(app.bundleID) && !hidden.contains(app.bundleID) {
          tiles.append(
            marks.apply(
              to: DockTile(
                id: "app:" + app.bundleID, kind: .app(bundleID: app.bundleID), name: app.name, isRunning: true,
                badge: badges[app.bundleID], itemIndex: index),
              app: app))
        }
      case .trash:
        tiles += windowTiles(minimized, itemIndex: index) { runningByID[$0]?.name ?? installedName($0) }
        tiles += imageTiles(diskImages, itemIndex: index, afterWindows: !minimized.isEmpty)
        tiles.append(DockTile(id: "trash", kind: .trash, name: "Trash", itemIndex: index))
      case .divider, .widget, .folder, .spacer, .link, .file, .appFolder:
        if let tile = otherTile(item, index: index, widget: widget, folderName: folderName) { tiles.append(tile) }
      }
    }
    return collapsingDividers(tiles)
  }

  /// A new widget joins the dock once, in its own group just before the Trash.
  static func addingWidget(_ id: String, columns: Int, to items: [DockItem]) -> [DockItem] {
    guard !items.contains(where: { $0.widgetID == id }) else { return items }
    var items = items
    var index = items.firstIndex(of: .trash) ?? items.endIndex
    if index > 0, items[index - 1] == .divider { index -= 1 }
    let widget = DockItem.widget(id: id, columns: columns)
    if index > 0, items[index - 1] != .divider, items[index - 1].widgetID == nil {
      items.insert(contentsOf: [.divider, widget], at: index)
    } else {
      items.insert(widget, at: index)
    }
    return normalized(items)
  }

  static func removingWidget(_ id: String, from items: [DockItem]) -> [DockItem] {
    normalized(items.filter { $0.widgetID != id })
  }

  static func resizingWidget(_ id: String, columns: Int, in items: [DockItem]) -> [DockItem] {
    items.map { $0.widgetID == id ? .widget(id: id, columns: columns) : $0 }
  }

  /// Moves a widget one place towards the start (`-1`) or the end (`+1`) of the dock.
  static func movingWidget(_ id: String, by step: Int, in items: [DockItem]) -> [DockItem] {
    guard let index = items.firstIndex(where: { $0.widgetID == id }) else { return items }
    let target = index + (step < 0 ? -1 : 1)
    guard items.indices.contains(target) else { return items }
    var items = items
    items.swapAt(index, target)
    return normalized(items)
  }

  // MARK: Spacers

  /// A new spacer right after the tile at `index` (before the Trash for the Trash or
  /// a minimised window, before the running apps for one of them).
  static func addingSpacer(
    _ spacer: DockItem = .newSpacer(), afterTileAt index: Int, tiles: [DockTile], items: [DockItem]
  ) -> [DockItem] {
    inserting(spacer, at: index + 1, tiles: tiles, items: items)
  }

  static func removingSpacer(_ id: String, from items: [DockItem]) -> [DockItem] {
    normalized(items.filter { $0.spacerID != id })
  }

  static func resizingSpacer(_ id: String, width: Double, in items: [DockItem]) -> [DockItem] {
    items.map { $0.spacerID == id ? .spacer(id: id, width: width) : $0 }
  }

  /// Moves a spacer one place towards the start (`-1`) or the end (`+1`) of the dock,
  /// never before Finder or past the Trash.
  static func movingSpacer(_ id: String, by step: Int, in items: [DockItem]) -> [DockItem] {
    guard let index = items.firstIndex(where: { $0.spacerID == id }) else { return items }
    let target = index + (step < 0 ? -1 : 1)
    guard items.indices.contains(target), items[target] != .trash, items[target] != .app(finder) else { return items }
    var items = items
    items.swapAt(index, target)
    return normalized(items)
  }

  /// The tile of an item that is not an app.
  private static func otherTile(
    _ item: DockItem, index: Int, widget: (String, Int) -> (name: String, columns: Int)?,
    folderName: (String) -> String?
  ) -> DockTile? {
    switch item {
    case .divider:
      return DockTile(id: "divider:\(index)", kind: .divider, name: "", itemIndex: index)
    case .widget(let id, let columns):
      guard let shown = widget(id, columns) else { return nil }
      return DockTile(
        id: "widget:" + id, kind: .widget(id: id, columns: max(shown.columns, 1)), name: shown.name,
        itemIndex: index)
    case .folder(let path):
      guard let name = folderName(path) else { return nil }
      return DockTile(id: "folder:" + path, kind: .folder(path: path), name: name, itemIndex: index)
    case .file(let path):
      guard let name = folderName(path) else { return nil }
      return DockTile(id: "file:" + path, kind: .file(path: path), name: name, itemIndex: index)
    case .spacer(let id, let width):
      let width = min(max(width, DockItem.spacerRange.lowerBound), DockItem.spacerRange.upperBound)
      return DockTile(id: "spacer:" + id, kind: .spacer(id: id, width: width), name: "", itemIndex: index)
    case .link, .appFolder:
      return launcherTile(item, index: index)
    case .app, .runningApps, .trash:
      return nil
    }
  }

  /// A divider, then one tile per minimised window, named by its title (or its app's
  /// name for a window without one). They belong to the Trash's place in the items.
  private static func windowTiles(
    _ windows: [MinimizedWindow], itemIndex: Int, name: (String) -> String?
  ) -> [DockTile] {
    guard !windows.isEmpty else { return [] }
    let divider = DockTile(id: "divider:windows", kind: .divider, name: "", itemIndex: itemIndex)
    return [divider]
      + windows.map { window in
        let title = window.title.isEmpty ? (window.bundleID.flatMap(name) ?? "Window") : window.title
        return DockTile(
          id: window.id, kind: .window(id: window.id, bundleID: window.bundleID), name: title, itemIndex: itemIndex)
      }
  }

  /// One tile per open disk image, just before the Trash: after a divider, or after
  /// the minimised windows' tiles in their group.
  private static func imageTiles(_ images: [DiskImage], itemIndex: Int, afterWindows: Bool) -> [DockTile] {
    guard !images.isEmpty else { return [] }
    let divider = DockTile(id: "divider:images", kind: .divider, name: "", itemIndex: itemIndex)
    return (afterWindows ? [] : [divider])
      + images.map { image in
        DockTile(id: "image:" + image.path, kind: .diskImage(path: image.path), name: image.name, itemIndex: itemIndex)
      }
  }

  // MARK: Dragging

  /// Tiles the user can drag along the bar: kept and running apps (not Finder, which
  /// stays first), widgets and folders. The Trash stays last.
  static func canDrag(_ tile: DockTile) -> Bool {
    switch tile.kind {
    case .app(let bundleID): bundleID != finder
    case .widget, .folder, .spacer, .diskImage, .link, .file, .appFolder: true
    case .trash, .divider, .window: false
    }
  }

  /// Tiles that can move along the bar: a disk image can only be dragged to the Trash.
  static func canMove(_ tile: DockTile) -> Bool { canDrag(tile) && !tile.isDiskImage }

  /// Tiles that leave the dock when dragged off it or onto the Trash. A running app
  /// that is not kept cannot leave: it is there because it runs.
  static func canRemove(_ tile: DockTile) -> Bool {
    guard canDrag(tile) else { return false }
    if case .app = tile.kind { return tile.isPinned }
    return true
  }

  /// The items after the tile at `from` was dropped at `destination`, an index into
  /// the tiles without it. Dropped next to running apps that are not kept, it lands
  /// before their group; a running app that is not kept becomes kept where it lands.
  static func moving(tileAt from: Int, to destination: Int, tiles: [DockTile], items: [DockItem]) -> [DockItem] {
    guard tiles.indices.contains(from), canMove(tiles[from]) else { return items }
    let dragged = tiles[from]
    var remaining = tiles
    remaining.remove(at: from)
    var result = items
    let item: DockItem
    var removed: Int?
    if case .app(let bundleID) = dragged.kind, !dragged.isPinned {
      item = .app(bundleID)
    } else {
      guard result.indices.contains(dragged.itemIndex) else { return items }
      item = result.remove(at: dragged.itemIndex)
      removed = dragged.itemIndex
    }
    var position: Int
    if remaining.indices.contains(destination) {
      position = remaining[destination].itemIndex
      if let removed, position > removed { position -= 1 }
    } else {
      position = result.firstIndex(of: .trash) ?? result.endIndex
    }
    if let trash = result.firstIndex(of: .trash), position > trash { position = trash }
    if result.first == .app(finder) { position = max(position, 1) }
    result.insert(item, at: min(max(position, 0), result.endIndex))
    return normalized(result)
  }

  /// A tile dragged off the dock or onto the Trash.
  static func removing(_ tile: DockTile, from items: [DockItem]) -> [DockItem] {
    guard canRemove(tile) else { return items }
    switch tile.kind {
    case .app(let bundleID): return unpinning(bundleID, in: items)
    case .widget(let id, _): return removingWidget(id, from: items)
    case .folder(let path): return normalized(items.filter { $0 != .folder(path: path) })
    case .file(let path): return normalized(items.filter { $0 != .file(path: path) })
    case .spacer(let id, _): return removingSpacer(id, from: items)
    case .link(let url): return normalized(items.filter { $0.linkURL != url })
    case .appFolder(let id, _): return normalized(items.filter { $0.appFolderID != id })
    case .trash, .divider, .window, .diskImage: return items
    }
  }

  /// Something dropped between tiles: an app becomes kept there, a folder joins there.
  /// `destination` is an index into the tiles, as for `moving`.
  static func inserting(_ item: DockItem, at destination: Int, tiles: [DockTile], items: [DockItem]) -> [DockItem] {
    guard !items.contains(item) else { return items }
    var result = items
    var position =
      tiles.indices.contains(destination)
      ? tiles[destination].itemIndex : (result.firstIndex(of: .trash) ?? result.endIndex)
    if let trash = result.firstIndex(of: .trash), position > trash { position = trash }
    if result.first == .app(finder) { position = max(position, 1) }
    result.insert(item, at: min(max(position, 0), result.endIndex))
    return normalized(result)
  }

  /// No divider right after another one, so adding and removing widgets does not pile
  /// dividers up in the saved dock.
  static func normalized(_ items: [DockItem]) -> [DockItem] {
    var result: [DockItem] = []
    for item in items {
      if item == .divider, result.last == .divider { continue }
      result.append(item)
    }
    return result
  }

  static func collapsingDividers(_ tiles: [DockTile]) -> [DockTile] {
    var result: [DockTile] = []
    for tile in tiles {
      if tile.isDivider, result.last?.isDivider ?? true { continue }
      result.append(tile)
    }
    if result.last?.isDivider == true { result.removeLast() }
    return result
  }
}
