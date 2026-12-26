// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import DesignSystem
import Foundation
import ModuleKit
import Testing

@testable import Island

@Suite("The notch's look")
@MainActor
struct IslandLookTests {
  @Test("it starts black, keeps the former Glass, and is saved")
  func saved() throws {
    let defaults = try #require(UserDefaults(suiteName: "notch-\(UUID().uuidString)"))
    let settings = ModuleSettingsStore(defaults: defaults)
    #expect(IslandLook.savedForNotch(in: settings, moduleID: "island") == .notch)
    #expect(IslandLook.notch.tint == nil && IslandLook.notch.material == .solid && IslandLook.notch.opacity == 1)
    try settings.set(true, forKey: "glassEnabled", moduleID: "island")
    #expect(IslandLook.savedForNotch(in: settings, moduleID: "island").material == .glass)
    let look = IslandLook(tint: "#101B33", corners: 12)
    try settings.set(look, forKey: IslandLook.notchKey, moduleID: "island")
    #expect(IslandLook.savedForNotch(in: settings, moduleID: "island") == look)
  }

  @Test("corners are the notch's at its height and the user's once out")
  func corners() {
    let radius = { IslandGeometry.cornerRadius(height: $0, notchHeight: 32, corners: $1) }
    for corners in [8.0, 36, 40] {
      #expect(radius(32, corners) == 16 && radius(200, corners) == corners)
    }
    #expect(radius(48, 8) > 8 && radius(48, 8) < 36)
  }

  @Test("black in the notch's line, blended only with a real notch")
  func blend() throws {
    #expect(IslandPresentation.allCases.filter(IslandBody.isInLine) == [.collapsed, .compact, .lock])
    let rect = CGRect(x: 0, y: 0, width: 180, height: 32)
    #expect(IslandBody.fade(height: 32, notch: NotchMetrics(rect: rect, isPhysical: true))?.fade == 0)
    #expect(IslandBody.fade(height: 56, notch: NotchMetrics(rect: rect, isPhysical: true))?.fade == 12)
    let open = try #require(IslandBody.fade(height: 160, notch: NotchMetrics(rect: rect, isPhysical: true)))
    #expect(open.black == 32 && open.fade == 36)
    #expect(IslandBody.fade(height: 160, notch: NotchMetrics(rect: rect, isPhysical: false)) == nil)
  }
}
