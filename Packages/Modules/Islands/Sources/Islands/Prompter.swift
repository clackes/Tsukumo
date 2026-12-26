// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Observation

/// NotchNook's Prompter in its Scroll mode: the text rises at a steady speed after a
/// three-second countdown, so it can be read near the camera. Voice mode (following
/// the reader's voice) would need the microphone and is not done.
///
/// The scroll is computed from the time, not stepped: while it runs the widget redraws
/// at 30 frames a second, and a single sleep stops it at the end of the text.
@MainActor
@Observable
final class PrompterModel {
  /// Running since `since` (in the future during the countdown) from `from` points.
  enum Phase: Equatable {
    case idle
    case running(since: Date, from: Double)
    case paused(at: Double)
  }

  private(set) var phase = Phase.idle
  /// Points a second.
  private(set) var speed = PrompterModel.defaultSpeed
  /// How far the text can rise: its height less the stage's, set by the widget.
  @ObservationIgnored var travel: Double = 0 {
    didSet { if travel != oldValue { scheduleEnd() } }
  }
  @ObservationIgnored var onSpeedChange: (@MainActor (Double) -> Void)?
  /// NotchNook's text sizes: Small, Medium (the size it had before) or Large.
  private(set) var textSize = PrompterTextSize.medium
  @ObservationIgnored var onTextSizeChange: (@MainActor (PrompterTextSize) -> Void)?
  @ObservationIgnored private var end: Task<Void, Never>?

  static let countdown: TimeInterval = 3
  static let defaultSpeed = 30.0
  /// NotchNook goes from 8 to 120.
  static let speeds = 10.0...120.0
  static let speedStep = 10.0

  var isRunning: Bool {
    if case .running = phase { return true }
    return false
  }

  /// The scroll in points at `date`: nothing during the countdown, never past the end.
  func offset(at date: Date) -> Double {
    switch phase {
    case .idle: return 0
    case .paused(let at): return at
    case .running(let since, let from):
      let moved = from + max(0, date.timeIntervalSince(since)) * speed
      return travel > 0 ? min(moved, travel) : moved
    }
  }

  /// Whole seconds left before the text starts to rise, during the countdown.
  func countdownLeft(at date: Date) -> Int? {
    guard case .running(let since, _) = phase else { return nil }
    let left = since.timeIntervalSince(date)
    return left > 0 ? Int(left.rounded(.up)) : nil
  }

  /// From the start after a countdown, or on from where it was paused.
  func play(now: Date = Date()) {
    switch phase {
    case .idle: phase = .running(since: now.addingTimeInterval(Self.countdown), from: 0)
    case .paused(let at):
      phase =
        at >= travel && travel > 0
        ? .running(since: now.addingTimeInterval(Self.countdown), from: 0)
        : .running(since: now, from: at)
    case .running: return
    }
    scheduleEnd(now: now)
  }

  /// A pause during the countdown goes back to the start.
  func pause(now: Date = Date()) {
    guard case .running(let since, _) = phase else { return }
    end?.cancel()
    phase = since > now ? .idle : .paused(at: offset(at: now))
  }

  func reset() {
    end?.cancel()
    phase = .idle
  }

  func setSpeed(_ value: Double, now: Date = Date()) {
    let value = min(max(value, Self.speeds.lowerBound), Self.speeds.upperBound)
    guard value != speed else { return }
    // Re-anchored, so the text does not jump.
    if case .running(let since, _) = phase, since <= now {
      phase = .running(since: now, from: offset(at: now))
    }
    speed = value
    onSpeedChange?(value)
    scheduleEnd(now: now)
  }

  /// One size smaller (-1) or larger (+1), within the three; the scroll keeps its place
  /// in points, the text reflows around it.
  func stepTextSize(_ step: Int) {
    let sizes = PrompterTextSize.allCases
    guard let index = sizes.firstIndex(of: textSize) else { return }
    let next = sizes[min(max(index + step, 0), sizes.count - 1)]
    guard next != textSize else { return }
    textSize = next
    onTextSizeChange?(next)
  }

  func setTextSize(_ value: PrompterTextSize) { textSize = value }

  /// The moment the text reaches its end, while running.
  func endDate() -> Date? {
    guard case .running(let since, let from) = phase, travel > 0, speed > 0 else { return nil }
    return since.addingTimeInterval(max(0, travel - from) / speed)
  }

  private func scheduleEnd(now: Date = Date()) {
    end?.cancel()
    guard let endDate = endDate() else { return }
    let seconds = max(0, endDate.timeIntervalSince(now))
    end = Task { [weak self] in
      try? await Task.sleep(for: .seconds(seconds))
      guard !Task.isCancelled, let self else { return }
      self.phase = .paused(at: self.travel)
    }
  }
}

/// The Prompter's text sizes (NotchNook's Small, Medium, Large), in points for the
/// 2×2 widget and for the wider 4×2 one under the camera.
enum PrompterTextSize: String, CaseIterable, Codable, Sendable {
  case small, medium, large

  func points(wide: Bool) -> Double {
    switch self {
    case .small: wide ? 14 : 12
    case .medium: wide ? 17 : 14
    case .large: wide ? 22 : 17
    }
  }

  /// The letter beside the buttons that change it.
  var letter: String {
    switch self {
    case .small: "S"
    case .medium: "M"
    case .large: "L"
    }
  }
}
