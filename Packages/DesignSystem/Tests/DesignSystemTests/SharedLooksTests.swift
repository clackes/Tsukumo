// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ModuleKit
import Testing

@testable import DesignSystem

@Suite("Looks shared by the dock and the islands")
@MainActor
struct SharedLooksTests {
  private func defaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "looks-\(UUID().uuidString)"))
  }

  @Test("the widgets' look starts as the dock's, or as the islands' was without a dock")
  func widgetSeed() throws {
    let empty = try defaults()
    #expect(ModuleSettingsStore(defaults: empty).shared(SharedWidgetLook.self).look == WidgetLook())
    let dock = try defaults()
    let saved = #"{"widgetOpacity":0.3,"widgetAccent":"pink","look":{"tileCorners":13},"clockStyle":{"seconds":true}}"#
    dock.set(Data(saved.utf8), forKey: "dev.local.tsukumo.settings.dock.settings")
    let shared = ModuleSettingsStore(defaults: dock).shared(SharedWidgetLook.self)
    #expect(shared.look.background == 0.3 && shared.look.accent == .pink && shared.look.clock.seconds)
    #expect(shared.look.corners == 13 && shared.look.cornerRadius == 19)
    shared.look.accent = .green
    // Kept from now on, whatever the dock's old save says.
    #expect(ModuleSettingsStore(defaults: dock).shared(SharedWidgetLook.self).look.accent == .green)
  }

  @Test("islands start as glass; presets are valid, distinct and dark enough for white text")
  func islandLook() throws {
    let defaults = try defaults()
    let shared = ModuleSettingsStore(defaults: defaults).shared(SharedIslandLook.self)
    #expect(shared.look == .standard && shared.look.tint == nil && shared.look.material == .glass)
    for preset in IslandLook.presets { #expect(preset.look.clamped == preset.look) }
    for hex in IslandLook.swatches { #expect(HexColor.underWhiteText(hex) == hex) }
    #expect(Set(IslandLook.presets.map(\.name)).count == IslandLook.presets.count)
    shared.look = IslandLook.presets[1].look
    #expect(ModuleSettingsStore(defaults: defaults).shared(SharedIslandLook.self).look == IslandLook.presets[1].look)
  }

  @Test("a light colour is darkened, a see-through solid is not allowed, unknown values are the default")
  func clamping() throws {
    #expect(HexColor.underWhiteText("#FFFFFF") != "#FFFFFF" && HexColor.underWhiteText("no") == nil)
    let json = ##"{"material":"future","tint":"#FFD60A","opacity":0.1,"corners":90}"##
    let look = try JSONDecoder().decode(IslandLook.self, from: Data(json.utf8))
    #expect(look.material == .solid && look.opacity == 0.6 && look.corners == 40)
    #expect(look.tint.map(HexColor.isDark) == true)
  }
}
