// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import Testing

@testable import Sound

@Suite("Sound: microphone")
@MainActor
struct MicrophoneTests {
  @Test("preferences saved before the mute shortcut existed still read, and the shortcut round-trips")
  func prefs() throws {
    let old = try JSONDecoder().decode(SoundPrefs.self, from: Data(#"{"blockMusic":true}"#.utf8))
    #expect(old.blockMusic && old.micMuteHotkey == nil)
    var prefs = SoundPrefs()
    prefs.micMuteHotkey = Hotkey(keyCode: 46, modifiers: 0x0100 | 0x0800)
    let decoded = try JSONDecoder().decode(SoundPrefs.self, from: JSONEncoder().encode(prefs))
    #expect(decoded == prefs)
  }

  @Test("a muted input that is not connected keeps its note for when it comes back")
  func absentDevice() throws {
    let suite = "dev.tsukumo.tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(["no-such-device-uid": 0.6], forKey: Microphone.savedKey)
    Microphone(defaults: defaults).unmuteAll()
    #expect(defaults.dictionary(forKey: Microphone.savedKey) as? [String: Double] == ["no-such-device-uid": 0.6])
  }
}
