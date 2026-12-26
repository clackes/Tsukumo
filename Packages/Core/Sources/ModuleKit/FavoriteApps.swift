// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Observation

/// The user's apps, one list for the whole app: those kept in the dock, the launcher's
/// pinned apps and the Apps widget are this list, so a change in one place shows in all.
/// Bundle identifiers, in the user's order. Finder is not in it: the dock always has it.
@MainActor
@Observable
public final class FavoriteApps: SharedSetting {
  public nonisolated static let finder = "com.apple.finder"

  public private(set) var apps: [String]
  @ObservationIgnored private let storage: SharedStorage
  private static let key = "favoriteApps"

  /// The first time, the apps the dock already keeps.
  public init(storage: SharedStorage) {
    self.storage = storage
    if let saved: [String] = storage.value(forKey: Self.key) {
      apps = Self.unique(saved)
    } else {
      let items = storage.former([FormerDockItem].self, forKey: "items", moduleID: "dock") ?? []
      apps = Self.unique(items.flatMap(\.apps))
      storage.set(apps, forKey: Self.key)
    }
  }

  public func contains(_ bundleID: String) -> Bool { apps.contains(bundleID) }

  public func replace(with new: [String]) {
    let new = Self.unique(new)
    guard new != apps else { return }
    apps = new
    storage.set(new, forKey: Self.key)
  }

  public func add(_ bundleIDs: [String]) { replace(with: apps + bundleIDs) }

  public func remove(_ bundleID: String) { replace(with: apps.filter { $0 != bundleID }) }

  /// Each app once, without Finder.
  public nonisolated static func unique(_ apps: [String]) -> [String] {
    var seen: Set<String> = [finder]
    return apps.filter { seen.insert($0).inserted }
  }

  /// The bundle identifier of the app at `path`; nil for a file, a folder or an app
  /// without one.
  public nonisolated static func bundleID(ofAppAt path: String) -> String? {
    path.hasSuffix(".app") ? Bundle(path: path)?.bundleIdentifier : nil
  }
}

/// The apps in one saved item of the dock: a kept app, or a folder of them.
private struct FormerDockItem: Decodable {
  var app: FormerDockApp?
  var appFolder: FormerDockFolder?
  var apps: [String] { app.map { [$0.id] } ?? appFolder?.apps ?? [] }
}

private struct FormerDockApp: Decodable {
  var id: String
  enum CodingKeys: String, CodingKey { case id = "_0" }
}

private struct FormerDockFolder: Decodable { var apps: [String] }
