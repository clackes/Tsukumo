// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit

/// Sound preferences. Missing keys take the default value.
struct SoundPrefs: Codable, Equatable, Sendable {
  /// The output change also applies to notifications and system sounds.
  var includeSystemEffects = true
  /// Closes Music as soon as it launches.
  var blockMusic = false
  /// App to open instead of Music (bundle id), if installed.
  var alternativeBundleID: String?
  /// Mutes or unmutes the microphone from anywhere.
  var micMuteHotkey: Hotkey?
  /// Lowers or mutes the speakers when headphones leave.
  var headphones = HeadphonesGuard()
  /// A card under the notch when headphones become the output (NotchNook's).
  var announcesHeadphones = true

  init() {}

  init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    includeSystemEffects = try values.decodeIfPresent(Bool.self, forKey: .includeSystemEffects) ?? true
    blockMusic = try values.decodeIfPresent(Bool.self, forKey: .blockMusic) ?? false
    alternativeBundleID = try values.decodeIfPresent(String.self, forKey: .alternativeBundleID)
    micMuteHotkey = try values.decodeIfPresent(Hotkey.self, forKey: .micMuteHotkey)
    headphones = (try? values.decodeIfPresent(HeadphonesGuard.self, forKey: .headphones)) ?? HeadphonesGuard()
    announcesHeadphones = try values.decodeIfPresent(Bool.self, forKey: .announcesHeadphones) ?? true
  }
}
