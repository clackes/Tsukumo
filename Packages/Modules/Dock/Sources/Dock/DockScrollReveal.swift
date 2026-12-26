// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// DockFix's "Scroll up to reveal windows": scrolling up on a running app's icon, with
/// a wheel or two fingers, shows its windows (App Exposé), once per gesture. A
/// trackpad's gesture runs from its start to its end, its momentum left out; a wheel
/// has no phases, so a pause ends its gesture.
struct ScrollReveal: Equatable {
  enum Phase: Equatable {
    case began, changed, ended, momentum, wheel
  }

  /// One scroll event: how far it moves up, in points, as the fingers or the wheel go
  /// (natural scrolling or not), its phase and its time.
  struct Event: Equatable {
    var upward: Double
    var phase: Phase
    var time: TimeInterval
  }

  /// How far up a gesture goes before the windows show: a wheel's notch is 10.
  static let threshold = 8.0
  /// A wheel's gesture ends after this long without an event.
  static let pause: TimeInterval = 0.3

  private var travelled = 0.0
  private var fired = false
  private var last: TimeInterval?

  /// Takes one event; true when the windows should show now.
  mutating func feed(_ event: Event) -> Bool {
    defer { last = event.time }
    switch event.phase {
    case .momentum:
      return false
    case .ended:
      reset()
      return false
    case .began:
      reset()
    case .wheel:
      if last.map({ event.time - $0 > Self.pause }) ?? true { reset() }
    case .changed:
      break
    }
    travelled = max(0, travelled + event.upward)
    guard !fired, travelled >= Self.threshold else { return false }
    fired = true
    return true
  }

  private mutating func reset() {
    travelled = 0
    fired = false
  }
}

extension ScrollReveal.Event {
  init(_ event: NSEvent) {
    let delta = Double(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 1 : 10)
    upward = event.isDirectionInvertedFromDevice ? -delta : delta
    time = event.timestamp
    if event.momentumPhase != [] {
      phase = .momentum
    } else if event.phase.contains(.began) {
      phase = .began
    } else if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
      phase = .ended
    } else {
      phase = event.phase == [] ? .wheel : .changed
    }
  }
}

extension DockBarView {
  /// Scrolling up on a running app's tile shows its windows, while someone listens.
  override func scrollWheel(with event: NSEvent) {
    if scrollTiles(with: event) { return }
    guard let onScrollUp, let index = tileIndex(at: convert(event.locationInWindow, from: nil)),
      displayTiles[index].bundleID != nil, displayTiles[index].isRunning
    else {
      super.scrollWheel(with: event)
      return
    }
    if scrollReveal.feed(ScrollReveal.Event(event)) { onScrollUp(displayTiles[index]) }
  }
}
