// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import QuartzCore

/// How many frames a second Tsukumo's own display links ask for: all those of the screen
/// the view is on (120 on ProMotion), and 60 in Low Power Mode. The links live only while
/// something moves, so a faster screen costs nothing at rest.
public enum MotionRate {
  @MainActor
  public static func range(for view: NSView) -> CAFrameRateRange {
    let fastest = (view.window?.screen ?? NSScreen.main)?.maximumFramesPerSecond ?? 60
    let frames = Float(frames(screen: fastest, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled))
    return CAFrameRateRange(minimum: min(30, frames), maximum: frames, preferred: frames)
  }

  static func frames(screen: Int, lowPower: Bool) -> Int {
    let screen = screen > 0 ? screen : 60
    return lowPower ? min(screen, 60) : screen
  }
}
