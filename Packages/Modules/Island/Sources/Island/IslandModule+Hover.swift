// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit

// MARK: - Opening on hover

/// NotchNook's open delay, and how long the island stays open once the pointer has
/// left: none by default, as before.
enum IslandHoverDelays {
  static let open: ClosedRange<Double> = 0...1
  static let close: ClosedRange<Double> = 0...2
  /// How long paused music stays in the closed notch (NotchNook: 0…16 s, 10).
  static let idle: ClosedRange<Double> = 0...16

  static func clampedOpen(_ value: Double) -> Double { min(max(value, open.lowerBound), open.upperBound) }
  static func clampedClose(_ value: Double) -> Double { min(max(value, close.lowerBound), close.upperBound) }
  static func clampedIdle(_ value: Double) -> Double { min(max(value, idle.lowerBound), idle.upperBound) }
}

/// NotchNook's haptic feedback (on there by default): a light tap on a Force Touch
/// trackpad as the island opens under the pointer. macOS plays it only while a finger
/// is on the trackpad; with a mouse nothing happens. No permission is needed.
@MainActor
enum IslandHaptics {
  static let pattern = NSHapticFeedbackManager.FeedbackPattern.levelChange

  static func opened() {
    NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
  }
}

extension IslandModule {
  func setActivation(_ value: IslandActivation) {
    model?.activation = value
    try? context.settings.set(value, forKey: "activation", moduleID: Self.descriptor.id)
  }

  func setWaitsForTyping(_ value: Bool) {
    model?.waitsForTyping = value
    try? context.settings.set(value, forKey: "waitsForTyping", moduleID: Self.descriptor.id)
  }

  /// Opens on hover unless a key was pressed a moment ago. Then it tries once more when
  /// the keys have been still long enough; leaving the island cancels the retry.
  func openOnHover() {
    // A card with buttons stays a card under the pointer, so its buttons can be pressed.
    if model?.activity?.hasActions == true { return }
    guard let model, model.waitsForTyping, let wait = TypingGuard.wait(sinceLastKey: TypingGuard.secondsSinceLastKey)
    else {
      isOpen = true
      if model?.opensWithHaptic == true { IslandHaptics.opened() }
      return
    }
    let retry = Task { [weak self] in
      try? await Task.sleep(for: .seconds(wait))
      guard !Task.isCancelled, let self else { return }
      self.cancelTypingRetry()
      self.openOnHover()
      self.update()
    }
    typingRetryToken = context.resources.addTask(retry)
  }

  /// Runs `change` now, or after `delay` seconds unless the pointer comes or goes
  /// meanwhile (`hoverChanged` cancels it).
  func afterHoverDelay(_ delay: Double, _ change: @escaping @MainActor (IslandModule) -> Void) {
    guard delay > 0 else {
      change(self)
      return
    }
    let task = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(Int(delay * 1000)))
      guard !Task.isCancelled, let self else { return }
      self.hoverDelayToken = nil
      change(self)
      self.update()
    }
    hoverDelayToken = context.resources.addTask(task)
  }

  func cancelHoverDelay() {
    if let hoverDelayToken { context.resources.cancel(hoverDelayToken) }
    hoverDelayToken = nil
  }

  func setOpensWithHaptic(_ value: Bool) {
    model?.opensWithHaptic = value
    try? context.settings.set(value, forKey: "opensWithHaptic", moduleID: Self.descriptor.id)
  }

  func setOpenDelay(_ value: Double) {
    let value = IslandHoverDelays.clampedOpen(value)
    model?.openDelay = value
    try? context.settings.set(value, forKey: "openDelay", moduleID: Self.descriptor.id)
  }

  func setCloseDelay(_ value: Double) {
    let value = IslandHoverDelays.clampedClose(value)
    model?.closeDelay = value
    try? context.settings.set(value, forKey: "closeDelay", moduleID: Self.descriptor.id)
  }

  /// With the pointer on the island a click comes next: what it opens is built before it,
  /// so the click only has to move it. Not at once, or the hover itself would start late:
  /// when the little growth under the pointer has all but settled.
  func prepareForClick(_ wanted: Bool) {
    if let prepareToken { context.resources.cancel(prepareToken) }
    prepareToken = nil
    guard wanted, let model else {
      model?.isPrepared = false
      return
    }
    let wait = Duration.milliseconds(Int(280 * model.animationSpeed.factor))
    prepareToken = context.resources.addTask(
      Task { [weak self] in
        try? await Task.sleep(for: wait)
        guard !Task.isCancelled, let self else { return }
        self.prepareToken = nil
        self.model?.isPrepared = true
      })
  }

  func cancelTypingRetry() {
    if let typingRetryToken { context.resources.cancel(typingRetryToken) }
    typingRetryToken = nil
  }
}
