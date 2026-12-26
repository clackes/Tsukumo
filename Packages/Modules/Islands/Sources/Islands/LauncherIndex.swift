// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreServices
import Foundation

/// An app in the launcher, with the documents it opened lately.
struct LauncherApp: Identifiable, Hashable, Sendable {
  var id: String { path }
  let path: String
  let name: String
  var lastUsed: Date
  var documents: [LauncherDocument] = []
}

/// A recently used file, opened with its app from the launcher.
struct LauncherDocument: Identifiable, Hashable, Sendable {
  var id: String { path }
  let path: String
  let name: String
  let lastUsed: Date
}

/// A file Spotlight saw used lately, with the app that opens it.
struct LauncherUse: Hashable, Sendable {
  let path: String
  let lastUsed: Date
  /// The app that opens it (documents only).
  var appPath: String?
}

/// The launcher's lists, from what Spotlight knows (DESIGN.md §2.1.7). Pure, so the
/// grouping, ordering and search are tested; the queries are below.
enum LauncherIndex {
  static let recentDays = 14
  static let appLimit = 40
  static let documentsPerApp = 20

  /// Recently used apps, newest first, each with its recent documents (newest first). An
  /// app that only opened documents lately is listed too, at its newest document's date.
  static func recents(apps: [LauncherUse], documents: [LauncherUse], name: (String) -> String) -> [LauncherApp] {
    var byPath: [String: LauncherApp] = [:]
    for use in apps where isListedApp(use.path) {
      let current = byPath[use.path]
      byPath[use.path] = LauncherApp(
        path: use.path, name: current?.name ?? name(use.path),
        lastUsed: max(current?.lastUsed ?? .distantPast, use.lastUsed))
    }
    for use in documents {
      guard let app = use.appPath, isListedApp(app) else { continue }
      var entry = byPath[app] ?? LauncherApp(path: app, name: name(app), lastUsed: use.lastUsed)
      entry.lastUsed = max(entry.lastUsed, use.lastUsed)
      if !entry.documents.contains(where: { $0.path == use.path }) {
        entry.documents.append(LauncherDocument(path: use.path, name: displayName(use.path), lastUsed: use.lastUsed))
      }
      byPath[app] = entry
    }
    return byPath.values
      .map { app in
        var app = app
        app.documents = Array(app.documents.sorted { $0.lastUsed > $1.lastUsed }.prefix(documentsPerApp))
        return app
      }
      .sorted { $0.lastUsed != $1.lastUsed ? $0.lastUsed > $1.lastUsed : $0.name < $1.name }
      .prefix(appLimit)
      .map { $0 }
  }

  /// Apps a person opens: not helpers inside other apps, not the system's background
  /// pieces in CoreServices (Finder excepted).
  static func isListedApp(_ path: String) -> Bool {
    guard path.hasSuffix(".app") else { return false }
    let inner = path.dropLast(4)
    if inner.contains(".app/") { return false }
    if path.hasPrefix("/System/Library/CoreServices/") { return path == "/System/Library/CoreServices/Finder.app" }
    return true
  }

  /// Files a person opened: in the home folder, not in Library or hidden folders.
  static func isListedDocument(_ path: String, home: String) -> Bool {
    guard path.hasPrefix(home + "/") else { return false }
    let relative = path.dropFirst(home.count + 1)
    if relative.hasPrefix("Library/") { return false }
    return !relative.split(separator: "/").contains { $0.hasPrefix(".") }
  }

  /// Apps and documents whose names contain the text (diacritics and case ignored),
  /// names starting with it first.
  static func search(_ text: String, apps: [LauncherApp], documents: [LauncherDocument], limit: Int = 30)
    -> (apps: [LauncherApp], documents: [LauncherDocument])
  {
    let query = text.trimmingCharacters(in: .whitespaces)
    guard !query.isEmpty else { return ([], []) }
    let wanted = fold(query)
    var rankedApps: [(app: LauncherApp, rank: Int)] = []
    for app in apps {
      if let rank = rank(app.name, wanted: wanted) { rankedApps.append((app, rank)) }
    }
    rankedApps.sort { first, second in
      if first.rank != second.rank { return first.rank < second.rank }
      return first.app.name.localizedStandardCompare(second.app.name) == .orderedAscending
    }
    var rankedDocuments: [(document: LauncherDocument, rank: Int)] = []
    for document in documents {
      if let rank = rank(document.name, wanted: wanted) { rankedDocuments.append((document, rank)) }
    }
    rankedDocuments.sort { first, second in
      if first.rank != second.rank { return first.rank < second.rank }
      return first.document.lastUsed > second.document.lastUsed
    }
    let appCount = min(rankedApps.count, limit)
    let foundApps = rankedApps.prefix(appCount).map(\.app)
    let foundDocuments = rankedDocuments.prefix(max(0, limit - appCount)).map(\.document)
    return (foundApps, foundDocuments)
  }

  /// 0: the name starts with the text; 1: a word does; 2: it is anywhere; nil: nowhere.
  static func rank(_ name: String, wanted: String) -> Int? {
    let folded = fold(name)
    if folded.hasPrefix(wanted) { return 0 }
    if folded.split(separator: " ").contains(where: { $0.hasPrefix(wanted) }) { return 1 }
    return folded.contains(wanted) ? 2 : nil
  }

  private static func fold(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
  }

  static func displayName(_ path: String) -> String {
    (path as NSString).lastPathComponent
  }
}

/// Spotlight queries for the launcher: run off the main thread when the launcher
/// appears or a search starts, never kept running (no live updates, no timer).
enum LauncherSpotlight {
  /// Apps used in the last `days` days.
  static func recentApps(days: Int = LauncherIndex.recentDays) -> [LauncherUse] {
    run(
      "kMDItemContentType == \"com.apple.application-bundle\" && kMDItemLastUsedDate >= $time.today(-\(days))",
      scopes: nil)
  }

  /// Files in the home folder used in the last `days` days, with the app that opens each.
  static func recentDocuments(days: Int = LauncherIndex.recentDays, limit: Int = 300) -> [LauncherUse] {
    let home = NSHomeDirectory()
    let query =
      "kMDItemLastUsedDate >= $time.today(-\(days)) && kMDItemContentType != \"com.apple.application-bundle\""
      + " && kMDItemContentType != \"public.folder\""
    return run(query, scopes: [home])
      .filter { LauncherIndex.isListedDocument($0.path, home: home) }
      .sorted { $0.lastUsed > $1.lastUsed }
      .prefix(limit)
      .map { use in
        var use = use
        let url = URL(fileURLWithPath: use.path) as CFURL
        if let app = LSCopyDefaultApplicationURLForURL(url, .all, nil)?.takeRetainedValue() {
          use.appPath = (app as URL).path
        }
        return use
      }
  }

  /// Every app in the Applications folders, for the search.
  static func installedApps() -> [LauncherUse] {
    let home = NSHomeDirectory()
    return run(
      "kMDItemContentType == \"com.apple.application-bundle\"",
      scopes: ["/Applications", "/System/Applications", home + "/Applications"])
  }

  private static func run(_ text: String, scopes: [String]?) -> [LauncherUse] {
    guard let query = MDQueryCreate(kCFAllocatorDefault, text as CFString, nil, nil) else { return [] }
    if let scopes { MDQuerySetSearchScope(query, scopes as CFArray, 0) }
    guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
    var uses: [LauncherUse] = []
    for index in 0..<MDQueryGetResultCount(query) {
      guard let raw = MDQueryGetResultAtIndex(query, index) else { continue }
      let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
      guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String else { continue }
      let date = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date ?? .distantPast
      uses.append(LauncherUse(path: path, lastUsed: date))
    }
    return uses
  }
}
