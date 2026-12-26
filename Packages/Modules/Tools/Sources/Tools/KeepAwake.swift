// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import IOKit.pwr_mgt
import Observation

/// Keep Awake (DESIGN.md §2.7): one IOKit power assertion while it is on, ended by
/// a single sleep to the chosen time. Nothing runs while it is off.
@MainActor
@Observable
final class KeepAwake {
  enum Length: String, Codable, CaseIterable, Sendable {
    case quarter, hour, twoHours, indefinitely

    var seconds: TimeInterval? {
      switch self {
      case .quarter: 15 * 60
      case .hour: 60 * 60
      case .twoHours: 2 * 60 * 60
      case .indefinitely: nil
      }
    }
  }

  private(set) var isOn = false
  /// When it ends; `nil` while on means until turned off.
  private(set) var end: Date?
  var length: Length = .hour {
    didSet { onPreferencesChange?() }
  }
  /// The display stays on too (otherwise only the Mac stays awake).
  var keepsDisplayOn = true {
    didSet {
      onPreferencesChange?()
      if isOn, keepsDisplayOn != oldValue { restart() }
    }
  }
  @ObservationIgnored var onPreferencesChange: (() -> Void)?
  @ObservationIgnored private var assertion = IOPMAssertionID(0)
  @ObservationIgnored private var finish: Task<Void, Never>?

  func start() {
    stop()
    hold(for: length.seconds)
  }

  func stop() {
    finish?.cancel()
    finish = nil
    if assertion != 0 {
      IOPMAssertionRelease(assertion)
      assertion = 0
    }
    isOn = false
    end = nil
  }

  /// Same end time, new kind of assertion (display on or off).
  private func restart() {
    let remaining = end.map { $0.timeIntervalSinceNow }
    stop()
    if let remaining, remaining <= 0 { return }
    hold(for: remaining)
  }

  private func hold(for seconds: TimeInterval?) {
    let type =
      keepsDisplayOn ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
    var id = IOPMAssertionID(0)
    let result = IOPMAssertionCreateWithName(
      type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Tsukumo Keep Awake" as CFString, &id)
    guard result == kIOReturnSuccess else { return }
    assertion = id
    isOn = true
    guard let seconds else { return }
    end = Date().addingTimeInterval(seconds)
    finish = Task { [weak self] in
      try? await Task.sleep(for: .seconds(seconds), tolerance: .seconds(5))
      guard !Task.isCancelled else { return }
      self?.stop()
    }
  }
}
