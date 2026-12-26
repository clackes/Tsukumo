// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import Testing

@testable import Island

@Suite("Island size offsets")
@MainActor
struct IslandSizeOffsetsTests {
  private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
  private var notch: NotchMetrics {
    NotchMetrics(rect: CGRect(x: 662, y: 950, width: 188, height: 32), isPhysical: true)
  }

  @Test("offsets stay in NotchNook's ranges, in whole points")
  func clamping() {
    let wild = IslandSizeOffsets(openWidth: 500, openHeight: -40, closedWidth: 30.4, closedHeight: .nan)
    #expect(
      wild.clamped == IslandSizeOffsets(openWidth: 80, openHeight: -12, closedWidth: 24, closedHeight: 0))
    let fine = IslandSizeOffsets(openWidth: -24, openHeight: 24, closedWidth: -24, closedHeight: 7.6)
    #expect(fine.clamped == IslandSizeOffsets(openWidth: -24, openHeight: 24, closedWidth: -24, closedHeight: 8))
  }

  @Test("zero offsets leave every shape as it was")
  func zero() {
    #expect(IslandSizeOffsets.zero.closedNotch(notch) == notch)
    for presentation in IslandPresentation.allCases {
      let plain = IslandGeometry.frame(for: presentation, notch: notch.rect, screenFrame: screen, extraHeight: 58)
      let zero = IslandGeometry.frame(
        for: presentation, notch: notch.rect, screenFrame: screen, extraHeight: 58, offsets: .zero)
      #expect(plain == zero)
    }
    #expect(IslandSizeOffsets.zero.bodyHeight == IslandGeometry.expandedBodyHeight)
  }

  @Test("the closed notch grows around the camera and keeps hanging from the top edge")
  func closed() {
    let wider = IslandSizeOffsets(closedWidth: 20, closedHeight: 6).closedNotch(notch)
    #expect(wider.rect.width == 208)
    #expect(wider.rect.height == 38)
    #expect(wider.rect.midX == notch.rect.midX)
    #expect(wider.rect.maxY == notch.rect.maxY)
    #expect(wider.isPhysical)
    let narrower = IslandSizeOffsets(closedWidth: -24, closedHeight: -24).closedNotch(notch)
    #expect(narrower.rect.width == 164)
    #expect(narrower.rect.height == 8)
    #expect(narrower.rect.maxY == notch.rect.maxY)
  }

  @Test("a screen without a notch keeps its pill")
  func pill() {
    let pill = NotchMetrics(rect: CGRect(x: 666, y: 958, width: 180, height: 24), isPhysical: false)
    #expect(IslandSizeOffsets(closedWidth: 24, closedHeight: 24).closedNotch(pill) == pill)
  }

  @Test("the open island takes the width and height offsets; the closed shapes do not")
  func open() {
    let offsets = IslandSizeOffsets(openWidth: 40, openHeight: -12)
    let plain = IslandGeometry.frame(for: .expanded, notch: notch.rect, screenFrame: screen)
    let sized = IslandGeometry.frame(for: .expanded, notch: notch.rect, screenFrame: screen, offsets: offsets)
    #expect(sized.width == plain.width + 40)
    #expect(sized.height == plain.height - 12)
    #expect(sized.maxY == notch.rect.maxY)
    #expect(abs(sized.midX - notch.rect.midX) <= 0.5)
    #expect(offsets.bodyHeight == IslandGeometry.expandedBodyHeight - 12)
    for presentation in IslandPresentation.allCases where presentation != .expanded {
      #expect(
        IslandGeometry.frame(for: presentation, notch: notch.rect, screenFrame: screen, offsets: offsets)
          == IslandGeometry.frame(for: presentation, notch: notch.rect, screenFrame: screen))
    }
  }

  @Test("the open island is never narrower than the notch, nor wider than the screen")
  func bounds() {
    let wide = CGRect(x: 0, y: 950, width: 500, height: 32)
    let narrowed = IslandGeometry.frame(
      for: .expanded, notch: wide, screenFrame: screen, offsets: IslandSizeOffsets(openWidth: -24))
    #expect(narrowed.width >= wide.width)
    let small = CGRect(x: 0, y: 0, width: 420, height: 982)
    let tiny = CGRect(x: 160, y: 950, width: 100, height: 32)
    let widened = IslandGeometry.frame(
      for: .expanded, notch: tiny, screenFrame: small, offsets: IslandSizeOffsets(openWidth: 80))
    #expect(widened.width == small.width)
  }

  @Test("settings labels show the sign")
  func labels() {
    #expect(IslandSizeSection.label(0) == "0 pt")
    #expect(IslandSizeSection.label(8) == "+8 pt")
    #expect(IslandSizeSection.label(-12) == "−12 pt")
  }

  @Test("the offsets survive saving and loading")
  func codable() throws {
    let offsets = IslandSizeOffsets(openWidth: 16, openHeight: 4, closedWidth: -6, closedHeight: 2)
    let data = try JSONEncoder().encode(offsets)
    #expect(try JSONDecoder().decode(IslandSizeOffsets.self, from: data) == offsets)
  }
}
