// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The Dock's live settings through CoreDock (HIServices, private): what System
/// Settings and System Events use to change the Dock without restarting it.
///
/// The Dock module needs it once after hiding Apple's Dock: when the Dock restarts
/// already auto-hidden, macOS can keep reserving the old Dock's space in
/// `NSScreen.visibleFrame` (64 pt on 22 Dec 2026, for over ten minutes and across a
/// `killall Dock`). Turning auto-hide on live made it release the space at once.
public enum CoreDockBridge {
  public static let frameworkPath =
    "/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices"
  public static let shared = FrameworkHandle(path: frameworkPath)

  private typealias GetAutoHide = @convention(c) () -> DarwinBoolean
  private typealias SetAutoHide = @convention(c) (DarwinBoolean) -> Void

  public static var isAvailable: Bool {
    shared.symbol("CoreDockSetAutoHideEnabled", as: SetAutoHide.self) != nil
  }

  /// `nil` if CoreDock is missing on this macOS.
  public static var isAutoHideEnabled: Bool? {
    shared.symbol("CoreDockGetAutoHideEnabled", as: GetAutoHide.self).map { $0().boolValue }
  }

  /// Turns the Dock's auto-hide on or off live. Returns `false` if CoreDock is missing.
  @discardableResult
  public static func setAutoHideEnabled(_ enabled: Bool) -> Bool {
    guard let set = shared.symbol("CoreDockSetAutoHideEnabled", as: SetAutoHide.self) else { return false }
    set(DarwinBoolean(enabled))
    return true
  }
}
