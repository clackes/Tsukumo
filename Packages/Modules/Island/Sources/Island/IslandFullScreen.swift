// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit

/// NotchNook's "hide in full-screen apps" (off by default): while a full-screen app is
/// in front on the island's screen, the island is out of sight. Read when the desktop
/// or the front app changes, and once more after the switching animation; nothing is
/// polled, and nothing is read while the option is off.
extension IslandModule {
  /// The workspace notices the island follows: the app in front and the desktop.
  func observeWorkspace() {
    observeFrontApp()
    let center = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
      context.resources.addObserver(name, center: center) { [weak self] in self?.desktopChanged() }
    }
  }

  func setHidesInFullScreen(_ value: Bool) {
    guard let model, model.hidesInFullScreen != value else { return }
    model.hidesInFullScreen = value
    try? context.settings.set(value, forKey: "hidesInFullScreen", moduleID: Self.descriptor.id)
    checkFullScreen()
  }

  /// Now, and again once the desktop has finished sliding in.
  private func desktopChanged() {
    guard model?.hidesInFullScreen == true else { return }
    checkFullScreen()
    if let fullScreenToken { context.resources.cancel(fullScreenToken) }
    let task = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(700))
      guard !Task.isCancelled, let self else { return }
      self.fullScreenToken = nil
      self.checkFullScreen()
    }
    fullScreenToken = context.resources.addTask(task)
  }

  private func checkFullScreen() {
    let hidden = model?.hidesInFullScreen == true && FullScreenSpace.isShowingNow(on: Self.islandScreen)
    panel?.isSuppressed = hidden
  }

  /// The screen with the notch, otherwise the one with the menu bar, as the panel's.
  static var islandScreen: NSScreen? {
    NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
  }
}
