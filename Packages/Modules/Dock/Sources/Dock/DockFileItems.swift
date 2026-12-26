// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

// MARK: Single files (DockFix's file items, DESIGN.md §2.2.3)

extension DockModule {
  /// Files join the dock once each, just before the Trash's group, in the order given;
  /// an app chosen among them is kept like any app.
  func addFiles(_ urls: [URL]) {
    var result = items
    for url in urls {
      if DockDrop.isApp(url), let bundleID = Bundle(url: url)?.bundleIdentifier {
        result = DockItems.pinning(bundleID, in: result)
      } else {
        result = DockItems.addingFile(url.path, to: result)
      }
    }
    changeItems(result)
  }

  /// "Add File…": the open panel needs Tsukumo in front for a moment. Folders have
  /// their own item ("Add Folder"), apps are kept from their own menu.
  func chooseFiles() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.allowsMultipleSelection = true
    panel.treatsFilePackagesAsDirectories = false
    panel.prompt = String(localized: "Add to Dock")
    NSApp.activate()
    guard panel.runModal() == .OK else { return }
    addFiles(panel.urls)
  }

  /// "Add File…" and "Add App Folder…" in every tile's menu.
  func addFileItems(to menu: NSMenu) {
    menu.addItem(DockMenuItem("Add File…") { [weak self] in self?.chooseFiles() })
    menu.addItem(DockMenuItem("Add App Folder…") { [weak self] in self?.chooseAppFolder() })
  }

  func fileMenu(path: String) -> NSMenu {
    let menu = NSMenu()
    let url = URL(fileURLWithPath: path)
    menu.addItem(DockMenuItem("Open") { NSWorkspace.shared.open(url) })
    menu.addItem(DockMenuItem("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) })
    menu.addItem(.separator())
    menu.addItem(
      DockMenuItem("Remove from Dock") { [weak self] in
        guard let self else { return }
        self.changeItems(DockItems.normalized(self.items.filter { $0 != .file(path: path) }))
      })
    return menu
  }
}

extension DockItems {
  /// A file joins the dock once, just before the Trash's group (after the websites
  /// and files already there).
  static func addingFile(_ path: String, to items: [DockItem]) -> [DockItem] {
    let file = DockItem.file(path: path)
    guard !path.isEmpty, !items.contains(file) else { return items }
    var items = items
    var index = items.firstIndex(of: .trash) ?? items.endIndex
    if index > 0, items[index - 1] == .divider { index -= 1 }
    items.insert(file, at: index)
    return normalized(items)
  }
}
