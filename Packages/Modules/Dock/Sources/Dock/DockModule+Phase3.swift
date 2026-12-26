// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

// MARK: Dragging tiles, dropping files, folders, windows (DESIGN.md §2.2.3, phase 3)

extension DockModule {
  func moveTile(from: Int, to destination: Int) {
    changeItems(DockItems.moving(tileAt: from, to: destination, tiles: tiles, items: items))
  }

  func removeTile(_ tile: DockTile) {
    // A disk image dropped on the Trash is ejected, as in Apple's Dock.
    if case .diskImage(let path) = tile.kind {
      ejectDiskImage(path: path)
      return
    }
    if tile.folderPath == popover.key || Self.detailKey(tileID: tile.id) == popover.key { popover.close() }
    changeItems(DockItems.removing(tile, from: items))
  }

  /// Files from another app: opened with an app, sent to the Trash (volumes ejected),
  /// moved or copied into a folder, or apps and a folder added to the dock.
  func handleDrop(_ urls: [URL], drop: DockDrop, copies: Bool) {
    switch drop {
    case .open(let bundleID):
      guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
      NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    case .trash:
      let volumes = urls.filter(DockDrop.isVolume)
      for volume in volumes { try? NSWorkspace.shared.unmountAndEjectDevice(at: volume) }
      let files = urls.filter { $0.isFileURL && !DockDrop.isVolume($0) }
      guard !files.isEmpty else { return }
      NSWorkspace.shared.recycle(files) { [weak self] _, _ in
        guard let self else { return }
        Task { @MainActor in self.refreshTrash() }
      }
    case .intoFolder(let path):
      Self.transfer(urls.filter(\.isFileURL), into: URL(fileURLWithPath: path, isDirectory: true), copies: copies)
    case .intoAppFolder(let id):
      addApps(urls.compactMap { Bundle(url: $0)?.bundleIdentifier }, toFolder: id)
    case .insert(let destination):
      var result = items
      for (offset, item) in DockDrop.items(for: urls).enumerated() {
        result = DockItems.inserting(item, at: destination + offset, tiles: tiles, items: result)
      }
      changeItems(result)
    }
  }

  /// Like the Finder: a move on the same volume, a copy across volumes or with ⌥. A file
  /// whose name is taken is left where it is.
  static func transfer(_ urls: [URL], into folder: URL, copies: Bool) {
    let manager = FileManager.default
    let folderVolume = try? folder.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
    for url in urls {
      let target = folder.appendingPathComponent(url.lastPathComponent)
      guard url.standardizedFileURL != target.standardizedFileURL, !manager.fileExists(atPath: target.path) else {
        continue
      }
      let volume = try? url.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
      if copies || volume == nil || !(volume?.isEqual(folderVolume) ?? false) {
        try? manager.copyItem(at: url, to: target)
      } else {
        try? manager.moveItem(at: url, to: target)
      }
    }
  }

  // MARK: Folders

  func addFolder(_ url: URL) {
    changeItems(DockItems.inserting(.folder(path: url.path), at: tiles.count, tiles: tiles, items: items))
  }

  /// "Add Folder › Choose…": the open panel needs Tsukumo in front for a moment.
  func chooseFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = String(localized: "Add to Dock")
    NSApp.activate()
    guard panel.runModal() == .OK, let url = panel.url else { return }
    addFolder(url)
  }

  func folderSort(_ path: String) -> DockFolderSort {
    preferences.folderSorts[path] ?? (path.hasSuffix("/Downloads") ? .dateAdded : .name)
  }

  func setFolderSort(_ sort: DockFolderSort, path: String) {
    var new = preferences
    new.folderSorts[path] = sort
    apply(new)
  }

  func folderStyle(_ path: String) -> DockFolderStyle { preferences.folderStyle(path) }

  func setFolderStyle(_ style: DockFolderStyle, path: String) {
    var new = preferences
    new.folderStyles[path] = style == .grid ? nil : style
    apply(new)
  }

  /// Opens the folder as it is set to (a grid or a fan above its tile, or its Finder
  /// window), or closes it if it is open.
  func toggleFolder(_ path: String, tileID: String, name: String) {
    if popover.key == path {
      popover.close()
      return
    }
    let folder = URL(fileURLWithPath: path, isDirectory: true)
    let style = folderStyle(path)
    if style == .finder {
      NSWorkspace.shared.open(folder)
      return
    }
    guard let rect = bar?.view.screenRect(forTileID: tileID) else { return }
    let entries = DockFolderContents.entries(of: folder, sort: folderSort(path))
    if style == .fan, let entries, !entries.isEmpty {
      let fan = DockFanView(
        entries: Array(entries.prefix(DockFanView.limit)), hasMore: entries.count > DockFanView.limit,
        onOpen: { [weak self] url in
          self?.popover.close()
          NSWorkspace.shared.open(url)
        },
        onOpenFolder: { [weak self] in
          self?.popover.close()
          NSWorkspace.shared.open(folder)
        })
      popover.show(fan, key: path, tileRect: rect, edge: preferences.edge)
      return
    }
    let view = DockFolderView(
      title: name, entries: entries,
      onOpen: { [weak self] url in
        self?.popover.close()
        NSWorkspace.shared.open(url)
      },
      onOpenFolder: { [weak self] in
        self?.popover.close()
        NSWorkspace.shared.open(folder)
      })
    if style == .centered, let screen = bar?.view.window?.screen ?? NSScreen.main {
      popover.showCentered(view, key: path, screen: screen)
      return
    }
    popover.show(view, key: path, tileRect: rect, edge: preferences.edge)
  }

  func folderMenu(path: String) -> NSMenu {
    let menu = NSMenu()
    let sorts = NSMenu()
    let current = folderSort(path)
    for sort in DockFolderSort.allCases {
      let item = DockMenuItem(sort.title) { [weak self] in self?.setFolderSort(sort, path: path) }
      item.state = sort == current ? .on : .off
      sorts.addItem(item)
    }
    let sortItem = NSMenuItem(title: "Sort By", action: nil, keyEquivalent: "")
    sortItem.submenu = sorts
    menu.addItem(sortItem)
    menu.addItem(styleItem(path: path))
    menu.addItem(
      DockMenuItem("Open in Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true)) })
    menu.addItem(.separator())
    menu.addItem(
      DockMenuItem("Remove from Dock") { [weak self] in
        guard let self, let tile = self.tiles.first(where: { $0.folderPath == path }) else { return }
        self.removeTile(tile)
      })
    return menu
  }

  /// "Open As": Grid, Fan (at the bottom edge) or Finder Window, for this folder.
  private func styleItem(path: String) -> NSMenuItem {
    let styles = NSMenu()
    let current = folderStyle(path)
    for style in DockFolderStyle.allCases where style != .fan || preferences.edge == .bottom {
      let item = DockMenuItem(style.title) { [weak self] in self?.setFolderStyle(style, path: path) }
      item.state = style == current ? .on : .off
      styles.addItem(item)
    }
    let item = NSMenuItem(title: "Open As", action: nil, keyEquivalent: "")
    item.submenu = styles
    return item
  }

  // MARK: Windows

  /// The app's windows at the top of its menu; a click brings that window forward.
  /// Minimised ones carry a diamond, as in Apple's Dock.
  func addWindows(of bundleID: String, to menu: NSMenu) {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return }
    let pid = app.processIdentifier
    let windows = DockWindows.windows(of: pid)
    guard !windows.isEmpty else { return }
    for window in windows {
      let item = DockMenuItem(window.title) { DockWindows.raise(window, pid: pid) }
      if window.isMinimized { item.state = .mixed }
      menu.addItem(item)
    }
    menu.addItem(.separator())
  }
}
