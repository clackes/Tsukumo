// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

@Suite("World clocks")
@MainActor
struct WorldClocksTests {
  private func zone(_ id: String) throws -> TimeZone { try #require(TimeZone(identifier: id)) }

  @Test("city names come from the zone, spaces for underscores")
  func cities() {
    #expect(WorldClocks.city("America/Los_Angeles") == "Los Angeles")
    #expect(WorldClocks.city("America/Argentina/Buenos_Aires") == "Buenos Aires")
    #expect(WorldClocks.city("UTC") == "UTC")
  }

  @Test("offsets: hours and half hours from here, and the day over there")
  func offsets() throws {
    // 22 Dec 2026, 08:00 in Zurich (UTC+1).
    let morning = Date(timeIntervalSince1970: 1_797_897_600 + 7 * 3600)
    let zurich = try zone("Europe/Zurich")
    let losAngeles = WorldClocks.offset(of: try zone("America/Los_Angeles"), from: zurich, at: morning)
    #expect(losAngeles.text == "−9h")
    #expect(losAngeles.day == -1)
    let tokyo = WorldClocks.offset(of: try zone("Asia/Tokyo"), from: zurich, at: morning)
    #expect(tokyo.text == "+8h")
    #expect(tokyo.day == 0)
    #expect(WorldClocks.offset(of: try zone("Asia/Kolkata"), from: zurich, at: morning).text == "+4:30h")
    let here = WorldClocks.offset(of: zurich, from: zurich, at: morning)
    #expect(here.day == 0)
    #expect(here.text == "±0h")
    // 20:00 in Zurich is the next day in Tokyo.
    let evening = morning.addingTimeInterval(12 * 3600)
    #expect(WorldClocks.offset(of: try zone("Asia/Tokyo"), from: zurich, at: evening).day == 1)
  }

  @Test("capsules show the time in digits without AM/PM, as the locale counts hours")
  func digits() throws {
    // 22 Dec 2026, 12:21 UTC: 21:21 in Tokyo, 4:21 in Los Angeles (Italian keeps one digit).
    let date = Date(timeIntervalSince1970: 1_797_897_600 + 12 * 3600 + 21 * 60)
    let tokyo = try zone("Asia/Tokyo")
    #expect(WorldClocks.digits(date, in: tokyo, locale: Locale(identifier: "it_IT")) == "21:21")
    #expect(WorldClocks.digits(date, in: tokyo, locale: Locale(identifier: "en_US")) == "9:21")
    // Korean and Traditional Chinese put AM/PM before the hour, with and without a space.
    #expect(WorldClocks.digits(date, in: tokyo, locale: Locale(identifier: "ko_KR")) == "9:21")
    #expect(WorldClocks.digits(date, in: tokyo, locale: Locale(identifier: "zh_TW")) == "9:21")
    let losAngeles = try zone("America/Los_Angeles")
    #expect(WorldClocks.digits(date, in: losAngeles, locale: Locale(identifier: "it_IT")) == "4:21")
  }

  @Test("a city's dial is white from 6:00 to 18:00 there")
  func daytime() throws {
    // 22 Dec 2026, 17:21 UTC: 9:21 in Los Angeles, 2:21 the next night in Tokyo.
    let date = Date(timeIntervalSince1970: 1_797_897_600 + 17 * 3600 + 21 * 60)
    #expect(WorldClocks.isDaytime(date, in: try zone("America/Los_Angeles")))
    #expect(!WorldClocks.isDaytime(date, in: try zone("Asia/Tokyo")))
    #expect(!WorldClocks.isDaytime(date.addingTimeInterval(-3 * 3600 - 22 * 60), in: try zone("America/Los_Angeles")))
  }

  @Test("1×1 holds two cities on capsules, 2×1 two dials, 2×2 and the strip's row four")
  func counts() {
    #expect(WorldClocks.count(for: .small) == 2)
    #expect(WorldClocks.count(for: .wide) == 2)
    #expect(WorldClocks.count(for: .large) == 4)
  }

  @Test("square face: ticks on the edge midpoints and inside the rounded corners")
  func squareFace() {
    let half: CGFloat = 33
    let corner: CGFloat = 13
    for quarter in 0..<4 {
      let distance = SquareFace.distance(at: Double(quarter) * .pi / 2, half: half, corner: corner)
      #expect(abs(distance - half) < 0.001)
    }
    // Diagonal: the corner's circle, centred 20 pt along each axis, 13 pt radius.
    let diagonal = SquareFace.distance(at: .pi / 4, half: half, corner: corner)
    #expect(abs(diagonal - (20 * 2.0.squareRoot() + 13)) < 0.001)
    // Without rounding the diagonal reaches the square's corner.
    let sharp = SquareFace.distance(at: .pi / 4, half: half, corner: 0)
    #expect(abs(sharp - half * 2.0.squareRoot()) < 0.001)
    // Off the corner (12:05) the tick still sits on the straight edge.
    let five = SquareFace.distance(at: .pi / 6, half: half, corner: corner)
    #expect(abs(five - half / cos(.pi / 6)) < 0.001)
    #expect(SquareFace.isLong(0) && SquareFace.isLong(55) && !SquareFace.isLong(7))
  }

  @Test("cities: added once, at most eight, removed and moved; unknown zones dropped")
  func model() {
    let model = WorldClocksModel(zones: ["Europe/Paris", "Mars/Olympus"])
    #expect(model.zones == ["Europe/Paris"])
    var saved: [String] = []
    model.onSave = { saved = $0 }
    model.add("Asia/Tokyo")
    model.add("Asia/Tokyo")
    model.add("Nowhere/City")
    #expect(model.zones == ["Europe/Paris", "Asia/Tokyo"])
    model.move("Asia/Tokyo", by: -1)
    #expect(saved == ["Asia/Tokyo", "Europe/Paris"])
    model.remove("Europe/Paris")
    #expect(model.zones == ["Asia/Tokyo"])
    for zone in TimeZone.knownTimeZoneIdentifiers.prefix(20) { model.add(zone) }
    #expect(model.zones.count == WorldClocks.largest)
    #expect(WorldClocksModel().zones == WorldClocks.defaultZones)
  }

  @Test("regions group the zones, without Etc")
  func regions() {
    let regions = WorldClocks.regions(["Europe/Paris", "Europe/Berlin", "Asia/Tokyo", "Etc/GMT+1", "UTC"])
    #expect(regions.map(\.0) == ["Asia", "Europe"])
    #expect(regions[1].1 == ["Europe/Berlin", "Europe/Paris"])
  }
}
