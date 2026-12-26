// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation

/// "Don't open while typing" (DESIGN.md §2.1.2), for the notch and the edge islands.
/// The time of the last key press comes from the window server when the pointer
/// arrives: no key monitor, no polling and no Input Monitoring permission (it is a
/// timestamp, never the keys).
public enum TypingGuard {
  /// Keys still for this long count as "not typing".
  public static let pause: TimeInterval = 0.8

  /// How long the hover must still wait, or `nil` if the island may open now.
  public static func wait(sinceLastKey: TimeInterval, pause: TimeInterval = pause) -> TimeInterval? {
    sinceLastKey < pause ? pause - max(0, sinceLastKey) : nil
  }

  public static var secondsSinceLastKey: TimeInterval {
    CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
  }
}
