// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import ModuleKit
import Testing

@testable import Dock

/// Auto-hide: the settings, the band at the edge and where the bar waits.
@Suite("Dock auto-hide")
@MainActor
struct DockAutoHideTests {
  private let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)

  @Test("off by default, without delays; delays kept within DockFix's ranges")
  func settings() throws {
    let old = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"edge":"left"}"#.utf8))
    #expect(!old.autoHides)
    #expect(old.revealDelay == 0)
    #expect(old.hideDelay == 0)
    let wild = try JSONDecoder().decode(
      DockSettings.self, from: Data(#"{"autoHides":true,"revealDelay":5,"hideDelay":-1}"#.utf8))
    #expect(wild.autoHides)
    #expect(wild.revealDelay == DockSettings.revealDelayRange.upperBound)
    #expect(wild.hideDelay == 0)
  }

  @Test("speeds: 1× by default, slower or faster, instant at the top of the range")
  func speeds() throws {
    #expect(DockSettings().revealSpeed == 1)
    #expect(DockAutoHide.duration(0.15, speed: 1) == 0.15)
    #expect(abs(DockAutoHide.duration(0.15, speed: 0.25) - 0.6) < 0.0001)
    #expect(DockAutoHide.duration(0.1, speed: 2) == 0.05)
    #expect(DockAutoHide.duration(0.1, speed: DockSettings.speedRange.upperBound) == 0)
    let wild = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"revealSpeed":10,"hideSpeed":0}"#.utf8))
    #expect(wild.revealSpeed == DockSettings.speedRange.upperBound)
    #expect(wild.hideSpeed == DockSettings.speedRange.lowerBound)
  }

  @Test("the band runs along the bar at the edge, and reaches the bar while it is out")
  func band() {
    let bottom = CGRect(x: 500, y: 8, width: 700, height: 72)
    #expect(
      DockAutoHide.triggerFrame(edge: .bottom, screen: screen, bar: bottom, distance: 8, revealed: false)
        == CGRect(x: 500, y: 0, width: 700, height: 3))
    #expect(
      DockAutoHide.triggerFrame(edge: .bottom, screen: screen, bar: bottom, distance: 8, revealed: true)
        == CGRect(x: 500, y: 0, width: 700, height: 8))
    #expect(
      DockAutoHide.triggerFrame(edge: .bottom, screen: screen, bar: bottom, distance: 0, revealed: true).height == 3)
    let left = CGRect(x: 8, y: 300, width: 72, height: 500)
    #expect(
      DockAutoHide.triggerFrame(edge: .left, screen: screen, bar: left, distance: 8, revealed: false)
        == CGRect(x: 0, y: 300, width: 3, height: 500))
    let right = CGRect(x: 1630, y: 300, width: 72, height: 500)
    #expect(
      DockAutoHide.triggerFrame(edge: .right, screen: screen, bar: right, distance: 8, revealed: false)
        == CGRect(x: 1707, y: 300, width: 3, height: 500))
  }

  @Test("the reveal sensitivity sets how deep the band is: 3 pt by default, 1 to 20")
  func sensitivity() throws {
    #expect(DockSettings().revealSensitivity == 3)
    let bottom = CGRect(x: 500, y: 8, width: 700, height: 72)
    let wide = { (revealed: Bool) in
      DockAutoHide.triggerFrame(
        edge: .bottom, screen: screen, bar: bottom, distance: 8, revealed: revealed, sensitivity: 12)
    }
    #expect(wide(false) == CGRect(x: 500, y: 0, width: 700, height: 12))
    #expect(wide(true).height == 8)
    let wild = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"revealSensitivity":90}"#.utf8))
    #expect(wild.revealSensitivity == DockSettings.sensitivityRange.upperBound)
  }

  @Test("in full-screen apps: at the edge by default; an unknown choice reads as the default")
  func fullScreenSetting() throws {
    #expect(DockSettings().fullScreen == .atEdge)
    let never = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"fullScreen":"never"}"#.utf8))
    #expect(never.fullScreen == .never)
    let newer = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"fullScreen":"sometimes"}"#.utf8))
    #expect(newer.fullScreen == .atEdge)
    #expect(DockAutoHide.behavior(overFullScreen: true).contains(.fullScreenAuxiliary))
    #expect(!DockAutoHide.behavior(overFullScreen: false).contains(.fullScreenAuxiliary))
  }

  @Test("a full-screen app is a normal window covering the whole screen, not Tsukumo's")
  func fullScreenApp() {
    let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)
    func window(_ rect: CGRect, layer: Int = 0, pid: Int32 = 42, alpha: Double = 1) -> [String: Any] {
      [
        kCGWindowLayer as String: layer, kCGWindowOwnerPID as String: pid, kCGWindowAlpha as String: alpha,
        kCGWindowBounds as String: rect.dictionaryRepresentation as NSDictionary,
      ]
    }
    let zoomed = window(CGRect(x: 0, y: 38, width: 1710, height: 1074))
    #expect(!FullScreenSpace.isShowing(on: screen, windows: [zoomed], ownPID: 7))
    #expect(FullScreenSpace.isShowing(on: screen, windows: [zoomed, window(screen)], ownPID: 7))
    #expect(!FullScreenSpace.isShowing(on: screen, windows: [window(screen, pid: 7)], ownPID: 7))
    #expect(!FullScreenSpace.isShowing(on: screen, windows: [window(screen, layer: 25)], ownPID: 7))
    #expect(!FullScreenSpace.isShowing(on: screen, windows: [window(screen, alpha: 0)], ownPID: 7))
  }

  @Test("hidden, the bar waits just past the edge, at the same place along it")
  func tucked() {
    let bottom = DockAutoHide.tuckedFrame(CGRect(x: 500, y: 8, width: 700, height: 72), edge: .bottom, screen: screen)
    #expect(bottom == CGRect(x: 500, y: -73, width: 700, height: 72))
    let left = DockAutoHide.tuckedFrame(CGRect(x: 8, y: 300, width: 72, height: 500), edge: .left, screen: screen)
    #expect(left.maxX == -1)
    #expect(left.minY == 300)
    let right = DockAutoHide.tuckedFrame(CGRect(x: 1630, y: 300, width: 72, height: 500), edge: .right, screen: screen)
    #expect(right.minX == screen.maxX + 1)
  }
}
