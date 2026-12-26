// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// Direction of a two-finger swipe on the island, as the fingers move.
enum IslandSwipe: Equatable, Sendable {
  case up, down, left, right

  enum Action: Equatable {
    case open, close
    /// +1 next page, −1 previous page.
    case page(Int)
    /// +1 next track, −1 previous track (NotchNook's horizontal swipes).
    case track(Int)
  }

  /// Down opens, up closes; left and right turn the pages of the open island and, on
  /// the closed one, change track when `changesTrack` (left the next one, as a page
  /// turned forward; the other way round when `invertsTrack`).
  func action(isOpen: Bool, changesTrack: Bool = false, invertsTrack: Bool = false) -> Action? {
    switch self {
    case .down: isOpen ? nil : .open
    case .up: isOpen ? .close : nil
    case .left, .right:
      if isOpen {
        .page(self == .left ? 1 : -1)
      } else if changesTrack {
        .track((self == .left) != invertsTrack ? 1 : -1)
      } else {
        nil
      }
    }
  }
}

/// Recognises two-finger swipes on the island from the trackpad's scroll
/// events (DESIGN.md §2.1.2): at most one swipe per gesture, on the dominant
/// axis. Inertia (`momentumPhase`) is ignored, so a flick never fires twice,
/// and a mouse wheel never swipes. Pure state, fed only while the pointer is
/// over the panel: no monitor of its own.
struct IslandSwipeRecognizer {
  enum Step: Equatable {
    case began, changed, ended, other
  }

  /// Finger travel, in points, before a swipe fires.
  static let threshold: CGFloat = 24
  /// The dominant axis must be this much longer than the other.
  static let dominance: CGFloat = 1.5

  private var travelX: CGFloat = 0
  private var travelY: CGFloat = 0
  private var fired = false

  /// `dx`/`dy`: finger travel of this event, positive to the right and downwards.
  mutating func feed(_ step: Step, dx: CGFloat, dy: CGFloat) -> IslandSwipe? {
    switch step {
    case .began:
      travelX = dx
      travelY = dy
      fired = false
    case .changed:
      travelX += dx
      travelY += dy
    case .ended:
      travelX = 0
      travelY = 0
      fired = false
      return nil
    case .other:
      return nil
    }
    guard !fired else { return nil }
    let horizontal = abs(travelX)
    let vertical = abs(travelY)
    if vertical >= Self.threshold, vertical > horizontal * Self.dominance {
      fired = true
      return travelY > 0 ? .down : .up
    }
    if horizontal >= Self.threshold, horizontal > vertical * Self.dominance {
      fired = true
      return travelX > 0 ? .right : .left
    }
    return nil
  }

  mutating func feed(_ event: NSEvent) -> IslandSwipe? {
    guard event.type == .scrollWheel, event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else {
      return nil
    }
    let step: Step =
      if event.phase.contains(.began) {
        .began
      } else if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
        .ended
      } else if event.phase.contains(.changed) {
        .changed
      } else {
        .other
      }
    // With natural scrolling the deltas already follow the fingers; otherwise they are reversed.
    let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
    return feed(step, dx: event.scrollingDeltaX * sign, dy: event.scrollingDeltaY * sign)
  }
}

/// The island's panel: hands the scroll events it receives to the swipe
/// recognizer before the views get them, and says when it is pressed.
final class IslandPanel: NSPanel {
  var onScroll: ((NSEvent) -> Void)?
  var onPress: (() -> Void)?

  /// Only for text in the open island: a note, or a page's name. Clicks elsewhere leave
  /// the keyboard where it is.
  var takesKeyboard = false

  override var canBecomeKey: Bool { takesKeyboard }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .scrollWheel { onScroll?(event) }
    if event.type == .leftMouseDown { onPress?() }
    super.sendEvent(event)
  }
}
