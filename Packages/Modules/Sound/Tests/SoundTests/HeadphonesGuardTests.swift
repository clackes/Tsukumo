// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreAudio
import Foundation
import Testing

@testable import Sound

@MainActor
@Suite("Sound: headphones guard")
struct HeadphonesGuardTests {
  private static let airPods = AudioDevice(id: 3, uid: "aa-bb", name: "AirPods", kind: .bluetooth)
  private static let jack = AudioDevice(id: 4, uid: "BuiltInHeadphoneOutputDevice", name: "Cuffie", kind: .builtIn)

  @Test("Bluetooth and the headphone jack are personal; speakers, displays and USB are not")
  func personal() {
    #expect(Self.airPods.isPersonal)
    #expect(Self.jack.isPersonal)
    #expect(!AudioDevice(id: 1, uid: "BuiltInSpeakerDevice", name: "Altoparlanti", kind: .builtIn).isPersonal)
    #expect(!AudioDevice(id: 2, uid: "d", name: "Schermo", kind: .display).isPersonal)
    #expect(!AudioDevice(id: 5, uid: "u", name: "DAC", kind: .usb).isPersonal)
  }

  @Test("only headphones to speakers counts, and it only ever lowers")
  func decisions() {
    let speakers = AudioDevice(id: 1, uid: "a", name: "Altoparlanti", kind: .builtIn)
    #expect(HeadphonesGuard.headphonesLeft(from: Self.airPods, to: speakers))
    #expect(!HeadphonesGuard.headphonesLeft(from: nil, to: speakers))
    #expect(!HeadphonesGuard.headphonesLeft(from: speakers, to: Self.airPods))
    #expect(!HeadphonesGuard.headphonesLeft(from: Self.airPods, to: Self.jack))

    var rule = HeadphonesGuard()
    #expect(rule.outcome(volume: 0.9, isMuted: false) == nil)
    rule.action = .lower
    #expect(rule.outcome(volume: 0.9, isMuted: false) == .lowered(0.25))
    #expect(rule.outcome(volume: 0.2, isMuted: false) == nil)
    #expect(rule.outcome(volume: 0.25, isMuted: false) == nil)
    #expect(rule.outcome(volume: 0.9, isMuted: true) == nil)
    #expect(rule.outcome(volume: nil, isMuted: false) == nil)
    rule.action = .mute
    #expect(rule.outcome(volume: 0.9, isMuted: false) == .muted)
    #expect(rule.outcome(volume: 0.9, isMuted: true) == nil)
    #expect(rule.outcome(volume: 0.9, isMuted: nil) == nil)
  }

  @Test("headphones disconnect: the speakers are lowered once and the notice is told")
  func lowersOnDisconnect() {
    let backend = FakeBackend()
    backend.devices.append(Self.airPods)
    backend.defaultID = Self.airPods.id
    backend.volumes = [1: 0.8, 3: 0.6]
    let model = SoundModel(backend: backend)
    model.headphones.action = .lower
    var outcomes: [HeadphonesGuard.Outcome] = []
    model.onHeadphonesLeft = { outcomes.append($0) }
    model.refresh()
    #expect(outcomes.isEmpty)

    backend.devices.removeLast()
    backend.defaultID = 1
    model.handle(.devices)
    #expect(backend.volumes[1] == 0.25)
    #expect(model.volume == 0.25)
    #expect(outcomes == [.lowered(0.25)])

    backend.volumes[1] = 0.7
    model.handle(.devices)
    #expect(backend.volumes[1] == 0.7)
    #expect(outcomes.count == 1)
  }

  @Test("out of the ears: the device stays but the output moves, so the guard acts")
  func outOfTheEars() {
    let backend = FakeBackend()
    backend.devices.append(Self.airPods)
    backend.defaultID = Self.airPods.id
    backend.volumes = [1: 0.8, 3: 0.6]
    let model = SoundModel(backend: backend)
    model.headphones.action = .mute
    model.refresh()
    backend.defaultID = 1
    model.handle(.devices)
    #expect(backend.muted[1] == true)
    #expect(backend.volumes[1] == 0.8)
  }

  @Test("choosing the speakers from Tsukumo's list is left alone")
  func ownChoice() {
    let backend = FakeBackend()
    backend.devices.append(Self.airPods)
    backend.defaultID = Self.airPods.id
    backend.volumes = [1: 0.8, 3: 0.6]
    let model = SoundModel(backend: backend)
    model.headphones.action = .lower
    model.refresh()
    model.select(backend.devices[0])
    model.handle(.devices)
    #expect(backend.volumes[1] == 0.8)
  }

  @Test("saved settings: missing keys and unknown actions take the defaults; the level is clamped")
  func decoding() throws {
    let old = try JSONDecoder().decode(SoundPrefs.self, from: Data(#"{"blockMusic":true}"#.utf8))
    #expect(old.headphones == HeadphonesGuard())
    let odd = try JSONDecoder().decode(HeadphonesGuard.self, from: Data(#"{"action":"shout","level":3}"#.utf8))
    #expect(odd.action == .off)
    #expect(odd.level == 1)
    var rule = HeadphonesGuard()
    rule.action = .mute
    rule.level = 0.4
    let back = try JSONDecoder().decode(HeadphonesGuard.self, from: JSONEncoder().encode(rule))
    #expect(back == rule)
  }

  @Test("Undo gives the speakers back their level, or their sound, while they still play")
  func undo() {
    let lowered = HeadphonesUndo(outcome: .lowered(0.25), volume: 0.8, outputUID: "speakers")
    #expect(lowered.restore(onOutput: "speakers") == .volume(0.8))
    #expect(lowered.restore(onOutput: "airpods") == nil)
    let muted = HeadphonesUndo(outcome: .muted, volume: 0.6, outputUID: "speakers")
    #expect(muted.restore(onOutput: "speakers") == .unmute)
    let unknown = HeadphonesUndo(outcome: .lowered(0.25), volume: nil, outputUID: "speakers")
    #expect(unknown.restore(onOutput: "speakers") == nil)
  }

  @Test("the card's Undo is Sound's own button")
  func undoButton() {
    #expect(SoundModule.undoHeadphones.id.hasPrefix("sound."))
    #expect(SoundModule.undoHeadphones.isPrimary)
  }
}
