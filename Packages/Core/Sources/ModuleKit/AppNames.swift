// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// App names in the user's language, as Apple's Dock and `NSRunningApplication` show
/// them. Tsukumo itself is English-only, so `FileManager.displayName(atPath:)` answers
/// in English: a pinned "Reminders" sat next to a running "Promemoria" (22 Dec 2026).
/// Shared by the Dock's tiles and the islands' launcher.
public enum AppNames {
  private static let keys = ["CFBundleDisplayName", "CFBundleName"]

  /// The name for a tile: the bundle's own localization for the user's languages,
  /// else the Finder's display name without the extension.
  public static func name(ofAppAt url: URL, languages: [String] = Locale.preferredLanguages) -> String {
    localizedName(ofAppAt: url, languages: languages)
      ?? (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension
  }

  /// The name from `InfoPlist.loctable` (one table for every language, Apple's apps)
  /// or from `<language>.lproj/InfoPlist.strings`. `nil` when neither has one for the
  /// best of the user's languages.
  public static func localizedName(ofAppAt url: URL, languages: [String]) -> String? {
    let resources = url.appendingPathComponent("Contents/Resources", isDirectory: true)
    let loctable = resources.appendingPathComponent("InfoPlist.loctable")
    if let table = NSDictionary(contentsOf: loctable) as? [String: Any] {
      let tables = table.compactMapValues { $0 as? [String: Any] }
      if let language = Bundle.preferredLocalizations(from: Array(tables.keys), forPreferences: languages).first,
        let name = name(in: tables[language])
      {
        return name
      }
    }
    let folders = (try? FileManager.default.contentsOfDirectory(atPath: resources.path)) ?? []
    let lprojLanguages = folders.filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(".lproj".count)) }
    guard let language = Bundle.preferredLocalizations(from: lprojLanguages, forPreferences: languages).first
    else { return nil }
    let strings = resources.appendingPathComponent("\(language).lproj/InfoPlist.strings")
    return name(in: NSDictionary(contentsOf: strings) as? [String: Any])
  }

  private static func name(in strings: [String: Any]?) -> String? {
    for key in keys {
      if let value = strings?[key] as? String, !value.isEmpty { return value }
    }
    return nil
  }
}
