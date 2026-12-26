// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DockSystem

// MARK: Clicks (phase 3: an action per modifier)

extension DockModule {
  func open(_ tile: DockTile, modifiers: NSEvent.ModifierFlags) {
    previews.hide()
    switch tile.kind {
    case .app(let bundleID):
      let isFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID
      perform(preferences.clickAction(modifiers: modifiers, appIsFront: isFront), bundleID: bundleID)
    case .trash: NSWorkspace.shared.open(TrashState.url)
    case .folder(let path): toggleFolder(path, tileID: tile.id, name: tile.name)
    case .window(let id, _): systemDockItems.restore(id)
    case .diskImage(let path): NSWorkspace.shared.open(URL(fileURLWithPath: path))
    case .link(let url): openLink(url)
    case .file(let path): NSWorkspace.shared.open(URL(fileURLWithPath: path))
    case .appFolder(let id, _): toggleAppFolder(id, tileID: tile.id)
    case .divider, .widget, .spacer: break
    }
  }

  /// Actions that need the app running open it instead when it is not.
  func perform(_ action: DockClickAction, bundleID: String) {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    switch action {
    case .nothing:
      break
    case .showInFinder:
      guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
      NSWorkspace.shared.activateFileViewerSelecting([url])
    case .bringForward:
      launch(bundleID)
    case .hide, .minimize, .quit, .hideOthers, .showAllWindows:
      if apps.isEmpty {
        launch(bundleID)
      } else {
        performOnRunning(action, apps: apps, bundleID: bundleID)
      }
    }
  }

  private func performOnRunning(_ action: DockClickAction, apps: [NSRunningApplication], bundleID: String) {
    switch action {
    case .hide: apps.forEach { $0.hide() }
    case .minimize: apps.forEach { DockWindows.minimizeAll(pid: $0.processIdentifier) }
    case .quit: apps.forEach { $0.terminate() }
    case .showAllWindows:
      // The app comes forward first: App Exposé shows the windows of the app in front.
      apps.first?.activate(options: [.activateAllWindows])
      context.resources.addTask(
        Task {
          try? await Task.sleep(for: .milliseconds(200))
          AppExpose.showFrontAppWindows()
        })
    case .hideOthers:
      launch(bundleID)
      for other in NSWorkspace.shared.runningApplications
      where other.activationPolicy == .regular && other.bundleIdentifier != bundleID {
        other.hide()
      }
    case .bringForward, .showInFinder, .nothing: break
    }
  }
}

extension DockSettings {
  /// How an app is brought forward: with all its windows, or only its main and key ones.
  var activationOptions: NSApplication.ActivationOptions { bringsAllWindows ? [.activateAllWindows] : [] }

  /// The action for a click with these modifiers (the click's own, not the keyboard's
  /// state now: posted and assistive clicks carry them too). ⌘ wins over ⌥ over ⇧.
  func clickAction(modifiers: NSEvent.ModifierFlags, appIsFront: Bool) -> DockClickAction {
    if modifiers.contains(.command) { return commandClick }
    if modifiers.contains(.option) { return optionClick }
    if modifiers.contains(.shift) { return shiftClick }
    return appIsFront ? frontAppClick : .bringForward
  }
}
