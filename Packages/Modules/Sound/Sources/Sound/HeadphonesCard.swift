// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit

/// NotchNook's card when AirPods or other headphones connect: under the notch, the
/// headphones' name with "Switch Back" (to the output that was playing) and "OK".
enum HeadphonesCard {
  static let switchBackID = "sound.switchBack"
  static let okID = "sound.headphonesOK"

  /// The headphones' own symbol when the name tells the model.
  static func symbol(for name: String) -> String {
    let name = name.lowercased()
    if name.contains("airpods max") { return "airpodsmax" }
    if name.contains("airpods pro") { return "airpodspro" }
    if name.contains("airpods") { return "airpods" }
    if name.contains("beats") { return "beats.headphones" }
    return "headphones"
  }

  static func alert(for headphones: AudioDevice) -> NotchAlert {
    NotchAlert(
      symbol: symbol(for: headphones.name), short: String(localized: "On"),
      title: headphones.name, tint: .blue,
      actions: [
        .init(id: switchBackID, title: String(localized: "Switch Back"), symbol: "speaker.wave.2.fill"),
        .init(id: okID, title: String(localized: "OK"), symbol: "checkmark", isPrimary: true),
      ])
  }
}

/// The way back offered by the card: to the output before the headphones, while the
/// headphones are still the output and that one is still there.
struct HeadphonesSwitchBack: Equatable, Sendable {
  let headphonesUID: String
  let previousUID: String

  func target(currentUID: String?, devices: [AudioDevice]) -> AudioDevice? {
    guard currentUID == headphonesUID else { return nil }
    return devices.first { $0.uid == previousUID }
  }
}

extension SoundModel {
  /// "Switch Back" on the card: the output before the headphones, as if chosen here.
  func switchBackFromHeadphones() {
    let currentUID = devices.first { $0.id == defaultID }?.uid
    guard let target = switchBack?.target(currentUID: currentUID, devices: devices) else { return }
    select(target)
  }
}
