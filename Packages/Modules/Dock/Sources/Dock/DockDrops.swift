// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import UniformTypeIdentifiers

/// Files dragged onto the dock from another app (DESIGN.md §2.2.3, phase 3).
enum DockDrop: Equatable {
  /// Open the files with this app.
  case open(bundleID: String)
  /// Files to the Trash, volumes ejected.
  case trash
  /// Move the files into this folder (copy across volumes, or with ⌥).
  case intoFolder(path: String)
  /// Apps, one folder, or web pages join the dock at this index among the tiles.
  case insert(destination: Int)
  /// Apps join this app folder.
  case intoAppFolder(id: String)

  /// Dragged apps, a single folder, or web addresses (from a browser's address bar)
  /// open a gap: they are added, as in Apple's Dock. Anything else acts on the tile
  /// under the pointer.
  static func insertsItems(_ urls: [URL]) -> Bool {
    guard !urls.isEmpty else { return false }
    if urls.allSatisfy(isWebPage) || urls.allSatisfy(isApp) { return true }
    return urls.count == 1 && isPlainFolder(urls[0])
  }

  /// An http or https address: a web page, not a file.
  static func isWebPage(_ url: URL) -> Bool {
    !url.isFileURL && DockLink.webURL(url.absoluteString) != nil
  }

  static func isApp(_ url: URL) -> Bool {
    guard url.isFileURL else { return false }
    return (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.conforms(to: .application) ?? false
  }

  /// A folder the Finder opens as a folder: not a package such as an app or a bundle.
  static func isPlainFolder(_ url: URL) -> Bool {
    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isVolumeKey])
    return values?.isDirectory == true && values?.isPackage != true && values?.isVolume != true
  }

  static func isVolume(_ url: URL) -> Bool {
    (try? url.resourceValues(forKeys: [.isVolumeKey]))?.isVolume ?? false
  }

  /// The items dropped apps, a folder and web pages become, in order. Apps without a
  /// bundle identifier are skipped.
  static func items(for urls: [URL]) -> [DockItem] {
    urls.compactMap { url in
      if isWebPage(url) { return DockLink.item(for: url) }
      if isApp(url) { return Bundle(url: url)?.bundleIdentifier.map(DockItem.app) }
      return isPlainFolder(url) ? .folder(path: url.path) : nil
    }
  }
}

// MARK: The bar as a drop target

extension DockBarView {
  /// Starts accepting files dragged from other apps.
  func registerForDrops() {
    registerForDraggedTypes([.fileURL, .URL])
  }

  /// Files, or web pages from a browser; other kinds of address are left out.
  private func draggedURLs(_ info: NSDraggingInfo) -> [URL] {
    let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
    return urls.filter { $0.isFileURL || DockDrop.isWebPage($0) }
  }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    isHovering = true
    onHover?(true)
    animateFocus(to: 1)
    return updateDrop(sender)
  }

  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    updateDrop(sender)
  }

  override func draggingExited(_ sender: NSDraggingInfo?) {
    endDrop()
  }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let urls = draggedURLs(sender)
    guard let drop = pendingDrop, !urls.isEmpty else { return false }
    let copies = sender.draggingSourceOperationMask == .copy
    onDrop?(urls, drop, copies)
    return true
  }

  override func concludeDragOperation(_ sender: NSDraggingInfo?) {
    endDrop()
  }

  /// Decides what a drop here would do, shows it (a gap, or the target tile dimmed)
  /// and tells the dragging app.
  private func updateDrop(_ info: NSDraggingInfo) -> NSDragOperation {
    let point = convert(info.draggingLocation, from: nil)
    pointer = point
    let drop = decideDrop(urls: draggedURLs(info), at: point)
    pendingDrop = drop
    show(drop)
    if link == nil { relayout() }
    return Self.operation(for: drop, sourceMask: info.draggingSourceOperationMask)
  }

  private func decideDrop(urls: [URL], at point: CGPoint) -> DockDrop? {
    // Apps held over an app folder join it; anywhere else they open a gap.
    if !urls.isEmpty, urls.allSatisfy(DockDrop.isApp), let index = tileIndex(at: point),
      case .appFolder(let id, _) = displayTiles[index].kind
    {
      return .intoAppFolder(id: id)
    }
    if DockDrop.insertsItems(urls) {
      return .insert(destination: dropTarget(at: point, excluding: nil).destination)
    }
    guard let index = tileIndex(at: point) else { return nil }
    switch displayTiles[index].kind {
    case .app(let bundleID): return .open(bundleID: bundleID)
    case .trash: return .trash
    case .folder(let path): return path.isEmpty ? nil : .intoFolder(path: path)
    case .widget, .divider, .window, .spacer, .diskImage, .link, .file, .appFolder: return nil
    }
  }

  /// A gap where items would join, or the target tile dimmed.
  private func show(_ drop: DockDrop?) {
    dropGap = nil
    pressedTileID = nil
    switch drop {
    case .insert(let destination): dropGap = destination
    case .open(let bundleID): pressedTileID = "app:" + bundleID
    case .intoFolder(let path): pressedTileID = "folder:" + path
    case .intoAppFolder(let id): pressedTileID = DockAppFolder.tileID(id)
    case .trash: pressedTileID = "trash"
    case nil: break
    }
  }

  private static func operation(for drop: DockDrop?, sourceMask: NSDragOperation) -> NSDragOperation {
    switch drop {
    case .open, .insert, .intoAppFolder: .copy
    case .trash: .delete
    case .intoFolder: sourceMask == .copy ? .copy : .move
    case nil: []
    }
  }

  private func endDrop() {
    pendingDrop = nil
    dropGap = nil
    pressedTileID = nil
    isHovering = false
    onHover?(false)
    animateFocus(to: 0)
    relayout()
  }
}
