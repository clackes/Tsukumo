// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import UniformTypeIdentifiers

/// DockFix's app folder: apps the user picks, shown as a small grid on one tile and
/// opened as a grid of apps above it. Not a folder on disk: the dock keeps the list.
enum DockAppFolder {
  static let defaultName = "Apps"
  /// Icons drawn on the tile: up to nine, three by three.
  static let tileLimit = 9

  static func tileID(_ id: String) -> String { "appfolder:" + id }

  /// Icons per row on the tile: one app fills it, up to four sit two by two.
  static func gridSide(count: Int) -> Int {
    switch count {
    case ...1: 1
    case 2...4: 2
    default: 3
    }
  }

  /// The tile: the first apps' icons on a dark, see-through plate, rows from the top.
  static func image(icons: [CGImage], pixels: CGFloat, corner: Double? = nil) -> CGImage? {
    guard let canvas = IconCanvas(pixels: pixels, corner: corner) else { return nil }
    canvas.fillBody(CGColor(gray: 0.1, alpha: 0.45))
    let body = canvas.body
    let shown = Array(icons.prefix(tileLimit))
    let side = gridSide(count: shown.count)
    let inset = body.width * (side == 1 ? 0.14 : 0.1)
    let gap = body.width * 0.05
    let cell = (body.width - 2 * inset - CGFloat(side - 1) * gap) / CGFloat(side)
    for (index, icon) in shown.enumerated() {
      let row = CGFloat(index / side)
      let column = CGFloat(index % side)
      let origin = CGPoint(
        x: body.minX + inset + column * (cell + gap), y: body.maxY - inset - (row + 1) * cell - row * gap)
      canvas.context.draw(icon, in: CGRect(origin: origin, size: CGSize(width: cell, height: cell)))
    }
    return canvas.context.makeImage()
  }

  /// The folder's name and apps.
  static func folder(_ id: String, in items: [DockItem]) -> (name: String, apps: [String])? {
    for item in items {
      if case .appFolder(let found, let name, let apps) = item, found == id { return (name, apps) }
    }
    return nil
  }

  /// A new app folder with `apps` (each once), just before the Trash's group, named
  /// "Apps" or "Apps 2" when another folder has that name.
  static func adding(
    apps: [String], name: String = defaultName, id: String = UUID().uuidString, to items: [DockItem]
  ) -> [DockItem] {
    let apps = unique(apps)
    guard !apps.isEmpty else { return items }
    let taken = Set(
      items.compactMap { item -> String? in
        if case .appFolder(_, let name, _) = item { return name.lowercased() }
        return nil
      })
    var folderName = name
    var number = 2
    while taken.contains(folderName.lowercased()) {
      folderName = "\(name) \(number)"
      number += 1
    }
    var items = items
    var index = items.firstIndex(of: .trash) ?? items.endIndex
    if index > 0, items[index - 1] == .divider { index -= 1 }
    items.insert(.appFolder(id: id, name: folderName, apps: apps), at: index)
    return DockItems.normalized(items)
  }

  /// Apps join the folder at its end; those already in it stay where they are.
  static func addingApps(_ apps: [String], toFolder id: String, in items: [DockItem]) -> [DockItem] {
    changing(id, in: items) { _, current in unique(current + apps) }
  }

  /// The app into the folder and, if it was kept in the dock, off the bar.
  static func movingApp(_ app: String, intoFolder id: String, in items: [DockItem]) -> [DockItem] {
    DockItems.normalized(addingApps([app], toFolder: id, in: items).filter { $0 != .app(app) })
  }

  static func removingApp(_ app: String, fromFolder id: String, in items: [DockItem]) -> [DockItem] {
    changing(id, in: items) { _, current in current.filter { $0 != app } }
  }

  /// The name trimmed; an empty one leaves the folder as it was.
  static func renaming(_ id: String, to name: String, in items: [DockItem]) -> [DockItem] {
    let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
    guard !trimmed.isEmpty else { return items }
    return items.map { item in
      guard case .appFolder(let found, _, let apps) = item, found == id else { return item }
      return .appFolder(id: id, name: trimmed, apps: apps)
    }
  }

  /// DockFix's app folder: its bundle identifiers (a list, or text split by commas)
  /// and its label.
  static func item(fromDockFix config: [String: Any]) -> DockItem? {
    let listed = (config["bundleIDs"] ?? config["apps"]).map { value -> [String] in
      if let list = value as? [String] { return list }
      return (value as? String)?.split(separator: ",").map(String.init) ?? []
    }
    let apps = unique((listed ?? []).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    guard !apps.isEmpty else { return nil }
    let label = ((config["label"] ?? config["name"] ?? config["title"]) as? String)?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return .appFolder(id: UUID().uuidString, name: label.flatMap { $0.isEmpty ? nil : $0 } ?? defaultName, apps: apps)
  }

  private static func changing(
    _ id: String, in items: [DockItem], _ change: (String, [String]) -> [String]
  ) -> [DockItem] {
    items.map { item in
      guard case .appFolder(let found, let name, let apps) = item, found == id else { return item }
      return .appFolder(id: id, name: name, apps: change(name, apps))
    }
  }

  private static func unique(_ apps: [String]) -> [String] {
    var seen: Set<String> = []
    return apps.filter { seen.insert($0).inserted }
  }
}

extension DockItems {
  /// The tile of a website or an app folder: kept by the dock, nothing to look up.
  static func launcherTile(_ item: DockItem, index: Int) -> DockTile? {
    switch item {
    case .link(let url, let title):
      DockTile(id: "link:" + url, kind: .link(url: url), name: title, itemIndex: index)
    case .appFolder(let id, let name, let apps):
      DockTile(id: DockAppFolder.tileID(id), kind: .appFolder(id: id, apps: apps), name: name, itemIndex: index)
    default:
      nil
    }
  }
}

extension DockItem {
  var appFolderID: String? {
    if case .appFolder(let id, _, _) = self { return id }
    return nil
  }
}

// MARK: App folders in the dock

extension DockModule {
  /// Opens the folder's grid above its tile, or closes it if it is open.
  func toggleAppFolder(_ id: String, tileID: String) {
    let key = DockAppFolder.tileID(id)
    if popover.key == key {
      popover.close()
      return
    }
    guard let folder = DockAppFolder.folder(id, in: items), let rect = bar?.view.screenRect(forTileID: tileID)
    else { return }
    let entries = folder.apps.compactMap { bundleID -> DockFolderEntry? in
      guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
      return DockFolderEntry(
        url: url, name: installedName(of: bundleID) ?? url.deletingPathExtension().lastPathComponent)
    }
    let view = DockFolderView(
      title: folder.name, entries: entries,
      onOpen: { [weak self] url in
        self?.popover.close()
        if let bundleID = Bundle(url: url)?.bundleIdentifier {
          self?.launch(bundleID)
        } else {
          NSWorkspace.shared.open(url)
        }
      },
      onOpenFolder: { [weak self] in
        self?.popover.close()
        self?.chooseApps(forFolder: id)
      }, actionTitle: "Add Apps…")
    popover.show(view, key: key, tileRect: rect, edge: preferences.edge)
  }

  /// The menu of a website, a file or an app folder.
  func launcherMenu(for tile: DockTile) -> NSMenu? {
    switch tile.kind {
    case .link(let url): linkMenu(url: url)
    case .file(let path): fileMenu(path: path)
    case .appFolder(let id, _): appFolderMenu(id: id)
    default: nil
    }
  }

  func appFolderMenu(id: String) -> NSMenu {
    let menu = NSMenu()
    guard let folder = DockAppFolder.folder(id, in: items) else { return menu }
    menu.addItem(DockMenuItem("Add Apps…") { [weak self] in self?.chooseApps(forFolder: id) })
    if !folder.apps.isEmpty {
      let apps = NSMenu()
      for bundleID in folder.apps {
        apps.addItem(
          DockMenuItem(installedName(of: bundleID) ?? bundleID) { [weak self] in
            self?.removeApp(bundleID, fromFolder: id)
          })
      }
      let parent = NSMenuItem(title: String(localized: "Remove App"), action: nil, keyEquivalent: "")
      parent.submenu = apps
      menu.addItem(parent)
    }
    menu.addItem(DockMenuItem("Rename…") { [weak self] in self?.renameAppFolder(id) })
    menu.addItem(.separator())
    menu.addItem(
      DockMenuItem("Remove from Dock") { [weak self] in
        guard let self else { return }
        if self.popover.key == DockAppFolder.tileID(id) { self.popover.close() }
        self.changeItems(DockItems.normalized(self.items.filter { $0.appFolderID != id }))
      })
    return menu
  }

  /// "Add App Folder…": the apps picked become a new folder before the Trash's group.
  func chooseAppFolder() {
    let apps = pickApps(prompt: String(localized: "Make App Folder"))
    guard !apps.isEmpty else { return }
    changeItems(DockAppFolder.adding(apps: apps, to: items))
  }

  func chooseApps(forFolder id: String) {
    let apps = pickApps(prompt: String(localized: "Add to Folder"))
    guard !apps.isEmpty else { return }
    addApps(apps, toFolder: id)
  }

  /// The tile keeps its layers when its apps change: its picture is drawn again.
  func addApps(_ apps: [String], toFolder id: String) {
    changeItems(DockAppFolder.addingApps(apps, toFolder: id, in: items))
    bar?.view.reloadImage(forTileID: DockAppFolder.tileID(id))
  }

  /// An app dropped on an app folder goes in; kept in the dock, it leaves the bar, as it
  /// now lives in the folder (a running app still shows while it runs).
  func moveApp(_ tile: DockTile, intoFolder id: String) {
    guard let bundleID = tile.bundleID else { return }
    changeItems(DockAppFolder.movingApp(bundleID, intoFolder: id, in: items))
    bar?.view.reloadImage(forTileID: DockAppFolder.tileID(id))
  }

  func removeApp(_ app: String, fromFolder id: String) {
    changeItems(DockAppFolder.removingApp(app, fromFolder: id, in: items))
    bar?.view.reloadImage(forTileID: DockAppFolder.tileID(id))
  }

  func renameAppFolder(_ id: String) {
    guard let folder = DockAppFolder.folder(id, in: items) else { return }
    let alert = NSAlert()
    alert.messageText = String(localized: "Rename App Folder")
    let field = NSTextField(string: folder.name)
    field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
    alert.accessoryView = field
    alert.addButton(withTitle: String(localized: "Rename"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    alert.window.initialFirstResponder = field
    NSApp.activate()
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    changeItems(DockAppFolder.renaming(id, to: field.stringValue, in: items))
  }

  /// The open panel in Applications, apps only; Tsukumo comes in front for a moment.
  private func pickApps(prompt: String) -> [String] {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.allowsMultipleSelection = true
    panel.allowedContentTypes = [.application]
    panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
    panel.prompt = prompt
    NSApp.activate()
    guard panel.runModal() == .OK else { return [] }
    return panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
  }
}
