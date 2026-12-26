// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI
import Testing

@testable import DesignSystem

@MainActor
@Suite("Status popover")
struct StatusPopoverTests {
  /// The Monitor icon as macOS 26 reported it on 21 Dec 2026, and the click it received.
  private let icon = CGRect(x: 1270, y: 1082, width: 100.5, height: 22)

  @Test("a click on the icon is left to toggle(); a click elsewhere closes")
  func clickOnIcon() {
    #expect(StatusPopover.isOnIcon(CGPoint(x: 1320, y: 1100), icon: icon))
    // Rounded edges still count as the icon.
    #expect(StatusPopover.isOnIcon(CGPoint(x: 1371, y: 1082), icon: icon))
    #expect(!StatusPopover.isOnIcon(CGPoint(x: 1380, y: 1100), icon: icon))
    #expect(!StatusPopover.isOnIcon(CGPoint(x: 1320, y: 900), icon: icon))
  }

  @Test("without a window the icon has no frame: every click closes")
  func noWindow() {
    #expect(!StatusPopover.isOnIcon(.zero, icon: .null))
  }

  @Test("the panel closes when the full-screen player opens, so the first Esc is the player's")
  func makesWayForFullScreen() {
    let popover = StatusPopover(button: NSStatusBarButton()) { AnyView(Color.clear.frame(height: 20)) }
    popover.show()
    #expect(popover.isOpen)
    NotificationCenter.default.post(name: NowPlayingFullScreen.didOpen, object: nil)
    #expect(!popover.isOpen)
  }
}
