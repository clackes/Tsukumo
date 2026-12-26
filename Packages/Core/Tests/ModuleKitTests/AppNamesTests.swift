// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import ModuleKit

/// Tile names follow the user's languages, not Tsukumo's (English) one.
@Suite("App names")
struct AppNamesTests {
  /// A fake `.app` with an English `CFBundleName` and the given resources.
  private func makeApp(_ name: String, resources: [String: [String: Any]]) throws -> URL {
    let app = FileManager.default.temporaryDirectory
      .appendingPathComponent("tsukumo-names-\(UUID().uuidString)/\(name).app", isDirectory: true)
    let contents = app.appendingPathComponent("Contents", isDirectory: true)
    try FileManager.default.createDirectory(
      at: contents.appendingPathComponent("Resources"), withIntermediateDirectories: true)
    try NSDictionary(dictionary: ["CFBundleName": name, "CFBundleIdentifier": "test.\(UUID().uuidString)"])
      .write(to: contents.appendingPathComponent("Info.plist"))
    for (path, value) in resources {
      let url = contents.appendingPathComponent("Resources/\(path)")
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try NSDictionary(dictionary: value).write(to: url)
    }
    return app
  }

  @Test("Apple's apps: the loctable's entry for the user's language")
  func loctable() throws {
    let app = try makeApp(
      "Reminders",
      resources: [
        "InfoPlist.loctable": [
          "en": ["CFBundleDisplayName": "Reminders", "CFBundleName": "Reminders"],
          "it": ["CFBundleDisplayName": "Promemoria", "CFBundleName": "Promemoria"],
          "de": ["CFBundleName": "Erinnerungen"],
        ]
      ])
    #expect(AppNames.name(ofAppAt: app, languages: ["it-IT"]) == "Promemoria")
    #expect(AppNames.name(ofAppAt: app, languages: ["de-CH", "it-IT"]) == "Erinnerungen")
    #expect(AppNames.name(ofAppAt: app, languages: ["en-GB"]) == "Reminders")
  }

  @Test("other apps: <language>.lproj/InfoPlist.strings")
  func lprojStrings() throws {
    let app = try makeApp(
      "Terminal",
      resources: [
        "it.lproj/InfoPlist.strings": ["CFBundleDisplayName": "Terminale"],
        "en.lproj/InfoPlist.strings": ["CFBundleGetInfoString": ""],
      ])
    #expect(AppNames.name(ofAppAt: app, languages: ["it-IT"]) == "Terminale")
  }

  @Test("no name for the language: the display name without .app")
  func fallback() throws {
    let app = try makeApp(
      "Google Chrome",
      resources: ["it.lproj/InfoPlist.strings": ["NSCameraUsageDescription": "Fotocamera"]])
    #expect(AppNames.localizedName(ofAppAt: app, languages: ["it-IT"]) == nil)
    #expect(AppNames.name(ofAppAt: app, languages: ["it-IT"]) == "Google Chrome")
  }
}
