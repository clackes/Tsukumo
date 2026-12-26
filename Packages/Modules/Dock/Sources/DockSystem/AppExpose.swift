// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreFoundation
import Darwin

/// Mission Control's App Exposé for the app in front: what Apple's Dock and DockFix's
/// "Show All Windows" open. Through CoreDock's notification (HIServices, private; checked
/// on 23 Dec 2026: the symbol is there and the Dock knows `com.apple.expose.front.awake`).
/// The Dock does it, so it works while the Dock is hidden.
public enum AppExpose {
  private typealias SendNotification = @convention(c) (CFString, Int32) -> Void
  static let notification = "com.apple.expose.front.awake"

  /// CoreDock answers: the click action can be offered.
  public static var isAvailable: Bool { sender() != nil }

  /// Shows the front app's windows. Returns `false` without CoreDock.
  @discardableResult
  public static func showFrontAppWindows() -> Bool {
    guard let send = sender() else { return false }
    send(notification as CFString, 0)
    return true
  }

  private static func sender() -> SendNotification? {
    let path = "/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices"
    guard let handle = dlopen(path, RTLD_LAZY), let pointer = dlsym(handle, "CoreDockSendNotification") else {
      return nil
    }
    return unsafeBitCast(pointer, to: SendNotification.self)
  }
}
