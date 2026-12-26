// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreAudio
import Foundation
import ModuleKit
import Testing

@testable import Sound

/// NotchNook's card when headphones connect, with the way back.
@MainActor
@Suite("Sound: headphones card")
struct HeadphonesCardTests {
  private static let airPods = AudioDevice(id: 3, uid: "aa-bb", name: "AirPods Pro", kind: .bluetooth)

  private func connected(_ model: SoundModel, _ backend: FakeBackend) {
    backend.devices.append(Self.airPods)
    backend.defaultID = Self.airPods.id
    model.handle(.devices)
  }

  @Test("headphones becoming the output count; leaving them, or launch, does not")
  func arrival() {
    let speakers = AudioDevice(id: 1, uid: "a", name: "Altoparlanti", kind: .builtIn)
    #expect(HeadphonesGuard.headphonesArrived(from: speakers, to: Self.airPods))
    #expect(!HeadphonesGuard.headphonesArrived(from: nil, to: Self.airPods))
    #expect(!HeadphonesGuard.headphonesArrived(from: Self.airPods, to: speakers))
    #expect(!HeadphonesGuard.headphonesArrived(from: Self.airPods, to: Self.airPods))
  }

  @Test("the card names them, with Switch Back and OK")
  func card() {
    let card = HeadphonesCard.alert(for: Self.airPods)
    #expect(card.symbol == "airpodspro")
    #expect(card.actions.map(\.id) == [HeadphonesCard.switchBackID, HeadphonesCard.okID])
    #expect(card.actions.map(\.isPrimary) == [false, true])
    #expect(card.title.contains("AirPods Pro"))
    #expect(HeadphonesCard.symbol(for: "AirPods Max") == "airpodsmax")
    #expect(HeadphonesCard.symbol(for: "AirPods di Marco") == "airpods")
    #expect(HeadphonesCard.symbol(for: "Beats Studio Pro") == "beats.headphones")
    #expect(HeadphonesCard.symbol(for: "Cuffie") == "headphones")
  }

  @Test("connecting tells the card once; Switch Back returns to the speakers")
  func switchBack() {
    let backend = FakeBackend()
    let model = SoundModel(backend: backend)
    var cards: [String] = []
    model.onHeadphonesArrived = { headphones, previous in cards.append("\(headphones.name)<\(previous.name)") }
    model.refresh()
    #expect(cards.isEmpty)
    connected(model, backend)
    #expect(cards == ["AirPods Pro<Altoparlanti"])
    model.handle(.devices)
    #expect(cards.count == 1)
    model.switchBackFromHeadphones()
    #expect(backend.defaultID == 1)
    // Chosen from Tsukumo: the guard does not take it for headphones leaving.
    #expect(backend.volumes[1] == 0.5)
  }

  @Test("no card when it is off, nor when Tsukumo's own list picks them")
  func quiet() {
    let backend = FakeBackend()
    let model = SoundModel(backend: backend)
    var cards = 0
    model.onHeadphonesArrived = { _, _ in cards += 1 }
    model.announcesHeadphones = false
    model.refresh()
    connected(model, backend)
    #expect(cards == 0)
    model.announcesHeadphones = true
    model.select(backend.devices[0])
    model.select(Self.airPods)
    model.handle(.devices)
    #expect(cards == 0)
  }

  @Test("Switch Back does nothing once the output has moved on")
  func stale() {
    let backend = FakeBackend()
    let model = SoundModel(backend: backend)
    model.refresh()
    connected(model, backend)
    backend.defaultID = 2
    model.handle(.devices)
    model.switchBackFromHeadphones()
    #expect(backend.defaultID == 2)
  }

  @Test("the card is on by default and older settings read so")
  func defaults() throws {
    #expect(SoundPrefs().announcesHeadphones)
    let old = try JSONDecoder().decode(SoundPrefs.self, from: Data(#"{"blockMusic":true}"#.utf8))
    #expect(old.announcesHeadphones)
  }
}
