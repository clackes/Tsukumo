// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Testing

@testable import ModuleKit

/// The full-screen check shared by the Dock and the Island.
@Suite("Full-screen space")
struct FullScreenSpaceTests {
  @Test("a screen's frame in the window list's coordinates")
  func coordinates() {
    // The primary screen keeps its place.
    let primary = CGRect(x: 0, y: 0, width: 1512, height: 982)
    #expect(FullScreenSpace.windowListRect(of: primary, primaryHeight: 982) == primary)
    // A display above the primary one has a negative y in the window list.
    let above = CGRect(x: 0, y: 982, width: 2560, height: 1440)
    #expect(
      FullScreenSpace.windowListRect(of: above, primaryHeight: 982) == CGRect(x: 0, y: -1440, width: 2560, height: 1440)
    )
    // One to the right, lower: further down in the window list.
    let right = CGRect(x: 1512, y: -100, width: 1920, height: 1080)
    #expect(FullScreenSpace.windowListRect(of: right, primaryHeight: 982).minY == 2)
  }

  @Test("a window covering the screen counts, unless it is ours, hidden or above the normal layer")
  func windows() {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    func window(_ rect: CGRect, pid: Int32 = 9, layer: Int = 0, alpha: Double = 1) -> [String: Any] {
      [
        kCGWindowLayer as String: layer, kCGWindowOwnerPID as String: pid, kCGWindowAlpha as String: alpha,
        kCGWindowBounds as String: rect.dictionaryRepresentation,
      ]
    }
    #expect(FullScreenSpace.isShowing(on: screen, windows: [window(screen)], ownPID: 7))
    #expect(!FullScreenSpace.isShowing(on: screen, windows: [window(screen, pid: 7)], ownPID: 7))
    #expect(!FullScreenSpace.isShowing(on: screen, windows: [window(screen, layer: 25)], ownPID: 7))
    #expect(!FullScreenSpace.isShowing(on: screen, windows: [window(screen, alpha: 0)], ownPID: 7))
    #expect(!FullScreenSpace.isShowing(on: screen, windows: [window(screen.insetBy(dx: 0, dy: 20))], ownPID: 7))
  }
}
