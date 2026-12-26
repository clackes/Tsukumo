// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

extension AudioDevice {
  /// Headphones someone wears: Bluetooth audio, or the built-in headphone jack
  /// (on Apple silicon a device of its own, present only while something is plugged in).
  var isPersonal: Bool {
    switch kind {
    case .bluetooth: true
    case .builtIn: uid.localizedCaseInsensitiveContains("headphone")
    default: false
    }
  }
}

/// Lowers or mutes the speakers when headphones stop being the output: unplugged,
/// out of the ears, switched off. A switch made from Tsukumo's own list does not count
/// (DESIGN §2.4.1). It only ever lowers: a quieter output is left alone.
struct HeadphonesGuard: Codable, Equatable, Sendable {
  enum Action: String, Codable, CaseIterable, Sendable {
    case off, lower, mute
  }

  enum Outcome: Equatable, Sendable {
    case lowered(Double)
    case muted
  }

  var action = Action.off
  /// Volume for the speakers after headphones leave, 0…1.
  var level = 0.25

  init() {}

  init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    action = (try? values.decodeIfPresent(Action.self, forKey: .action)) ?? .off
    level = VolumeScale.clamped(try values.decodeIfPresent(Double.self, forKey: .level) ?? 0.25)
  }

  /// The output went from headphones to something everyone hears.
  static func headphonesLeft(from previous: AudioDevice?, to current: AudioDevice) -> Bool {
    guard let previous, previous.uid != current.uid else { return false }
    return previous.isPersonal && !current.isPersonal
  }

  /// The output moved to headphones from another device (not at launch).
  static func headphonesArrived(from previous: AudioDevice?, to current: AudioDevice) -> Bool {
    guard let previous, previous.uid != current.uid else { return false }
    return current.isPersonal
  }

  /// What to do with the new output's levels; `nil` if nothing.
  func outcome(volume: Double?, isMuted: Bool?) -> Outcome? {
    switch action {
    case .off:
      return nil
    case .lower:
      guard let volume, isMuted != true, VolumeScale.percent(volume) > VolumeScale.percent(level) else { return nil }
      return .lowered(level)
    case .mute:
      return isMuted == false ? .muted : nil
    }
  }
}

/// What the guard changed, put back by "Undo" on its card while the same output plays.
struct HeadphonesUndo: Equatable, Sendable {
  enum Restore: Equatable, Sendable {
    case volume(Double)
    case unmute
  }

  let outcome: HeadphonesGuard.Outcome
  /// The volume before it was lowered.
  let volume: Double?
  let outputUID: String

  /// Nothing once the output has changed again: the old level was for that output.
  func restore(onOutput uid: String) -> Restore? {
    guard uid == outputUID else { return nil }
    switch outcome {
    case .lowered: return volume.map { .volume($0) }
    case .muted: return .unmute
    }
  }
}
