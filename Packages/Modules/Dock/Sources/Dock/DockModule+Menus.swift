// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit

// MARK: Menus

extension DockModule {
  /// The menu of a tile, by its kind; previews give way to it.
  func menu(for tile: DockTile) -> NSMenu? {
    previews.hide()
    return switch tile.kind {
    case .app(let bundleID): appMenu(for: tile, bundleID: bundleID)
    case .trash: trashMenu(for: tile)
    case .widget(let id, let columns): widgetMenu(for: tile, id: id, columns: columns)
    case .folder(let path): folderMenu(path: path)
    case .window(let id, _): windowMenu(id: id, title: tile.name)
    case .diskImage(let path): diskImageMenu(path: path)
    case .spacer(let id, let width): spacerMenu(for: tile, id: id, width: width)
    case .link, .file, .appFolder: launcherMenu(for: tile)
    case .divider: nil
    }
  }

  /// An app's menu: Open when it is not running, then the sections in the user's
  /// order (DockAppMenu.swift), then the Add menus.
  private func appMenu(for tile: DockTile, bundleID: String) -> NSMenu {
    let menu = NSMenu()
    if !tile.isRunning {
      menu.addItem(DockMenuItem("Open") { [weak self] in self?.launch(bundleID) })
    }
    for section in preferences.appMenu.shown {
      let part = NSMenu()
      addAppMenuSection(section, tile: tile, bundleID: bundleID, to: part)
      DockAppMenuLayout.append(part, to: menu)
    }
    addAddMenus(to: menu, after: tile)
    return menu
  }

  private func trashMenu(for tile: DockTile) -> NSMenu {
    let menu = NSMenu()
    menu.addItem(DockMenuItem("Open") { NSWorkspace.shared.open(TrashState.url) })
    addTrashIconItems(to: menu)
    addAddMenus(to: menu, after: tile)
    return menu
  }

  /// A widget's menu: its width, its place, removing it, and adding another one.
  private func widgetMenu(for tile: DockTile, id: String, columns: Int) -> NSMenu {
    let menu = NSMenu()
    let allowed = context.widgets.descriptor(id).map { DockWidgets.columnsAllowed($0.sizes) } ?? []
    if allowed.count > 1, preferences.edge == .bottom {
      for width in allowed {
        let item = DockMenuItem(Self.widthTitle(width)) { [weak self] in self?.setWidgetColumns(width, id: id) }
        item.state = width == columns ? .on : .off
        menu.addItem(item)
      }
      menu.addItem(.separator())
    }
    let towardStart = preferences.edge == .bottom ? "Move Left" : "Move Up"
    let towardEnd = preferences.edge == .bottom ? "Move Right" : "Move Down"
    menu.addItem(DockMenuItem(towardStart) { [weak self] in self?.moveWidget(id, by: -1) })
    menu.addItem(DockMenuItem(towardEnd) { [weak self] in self?.moveWidget(id, by: 1) })
    menu.addItem(.separator())
    if id == Self.nowPlayingWidgetID { addFloatingPlayerItem(to: menu) }
    menu.addItem(DockMenuItem("Remove Widget") { [weak self] in self?.removeWidget(id) })
    addAddMenus(to: menu, after: tile)
    return menu
  }

  /// A spacer's menu: its width, its place, removing it, and adding things.
  private func spacerMenu(for tile: DockTile, id: String, width: Double) -> NSMenu {
    let menu = NSMenu()
    for choice in DockItem.spacerWidths {
      let item = DockMenuItem(Self.spacerWidthTitle(choice)) { [weak self] in self?.setSpacerWidth(choice, id: id) }
      item.state = abs(choice - width) < 0.001 ? .on : .off
      menu.addItem(item)
    }
    menu.addItem(.separator())
    let towardStart = preferences.edge == .bottom ? "Move Left" : "Move Up"
    let towardEnd = preferences.edge == .bottom ? "Move Right" : "Move Down"
    menu.addItem(DockMenuItem(towardStart) { [weak self] in self?.moveSpacer(id, by: -1) })
    menu.addItem(DockMenuItem(towardEnd) { [weak self] in self?.moveSpacer(id, by: 1) })
    menu.addItem(.separator())
    menu.addItem(DockMenuItem("Remove Spacer") { [weak self] in self?.removeSpacer(id) })
    addAddMenus(to: menu, after: tile)
    return menu
  }

  /// "Add Widget", "Add Folder", "Add File…" and "Add Spacer" (right after `tile`), at
  /// the end of every tile's menu.
  private func addAddMenus(to menu: NSMenu, after tile: DockTile) {
    menu.addItem(.separator())
    addWidgetSubmenu(to: menu)
    let folders = NSMenu()
    let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    if let downloads, !items.contains(.folder(path: downloads.path)) {
      let item = DockMenuItem("Downloads") { [weak self] in self?.addFolder(downloads) }
      item.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
      folders.addItem(item)
    }
    folders.addItem(DockMenuItem("Choose…") { [weak self] in self?.chooseFolder() })
    let parent = NSMenuItem(title: "Add Folder", action: nil, keyEquivalent: "")
    parent.submenu = folders
    menu.addItem(parent)
    addFileItems(to: menu)
    menu.addItem(DockMenuItem("Add Spacer") { [weak self] in self?.addSpacer(after: tile) })
    addProfilesMenu(to: menu)
    menu.addItem(.separator())
    menu.addItem(DockMenuItem("Dock Settings…") { [weak self] in self?.openOwnSettings() })
  }

  /// Tsukumo's Settings at the Dock's page, asked for on the bus (DockFix's Settings entry).
  private func openOwnSettings() {
    context.events.requestSettings(of: Self.descriptor.id)
  }

  /// "Add Widget": every widget that can join the dock.
  private func addWidgetSubmenu(to menu: NSMenu) {
    let addable = addableWidgets
    guard !addable.isEmpty else { return }
    let submenu = NSMenu()
    for descriptor in addable {
      let item = DockMenuItem(descriptor.nameKey) { [weak self] in self?.addWidget(descriptor) }
      item.image = NSImage(systemSymbolName: descriptor.symbol, accessibilityDescription: nil)
      submenu.addItem(item)
    }
    let parent = NSMenuItem(title: "Add Widget", action: nil, keyEquivalent: "")
    parent.submenu = submenu
    menu.addItem(parent)
  }

  static func spacerWidthTitle(_ width: Double) -> String {
    switch width {
    case ..<0.3: "Quarter of an Icon"
    case ..<0.75: "Half an Icon"
    case ..<1.5: "One Icon"
    default: "Two Icons"
    }
  }

  static func widthTitle(_ columns: Int) -> String {
    switch columns {
    case 1: "Small"
    case 2: "Wide"
    default: "Extra Wide"
    }
  }
}

/// A menu item that runs a closure.
final class DockMenuItem: NSMenuItem {
  private let handler: @MainActor () -> Void

  init(_ title: String, handler: @escaping @MainActor () -> Void) {
    self.handler = handler
    super.init(title: title, action: #selector(run), keyEquivalent: "")
    target = self
  }

  @available(*, unavailable)
  required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  @objc private func run() {
    let handler = handler
    MainActor.assumeIsolated { handler() }
  }
}
