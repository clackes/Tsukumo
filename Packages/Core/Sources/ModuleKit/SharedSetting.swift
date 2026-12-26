// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// A choice shared by several modules, such as the widgets' look: one instance for the
/// whole app, kept outside every module's own settings. It exists from the first time
/// a module asks for it.
@MainActor
public protocol SharedSetting: AnyObject {
  init(storage: SharedStorage)
}

/// Where a ``SharedSetting`` keeps its value, and where modules kept it before it was
/// shared, read once to carry the user's choice over.
@MainActor
public struct SharedStorage {
  let defaults: UserDefaults
  let prefix: String

  public func value<Value: Decodable>(forKey key: String, as type: Value.Type = Value.self) -> Value? {
    decode(type, "\(prefix).shared.\(key)")
  }

  public func set<Value: Encodable>(_ value: Value, forKey key: String) {
    guard let data = try? JSONEncoder().encode(value) else { return }
    defaults.set(data, forKey: "\(prefix).shared.\(key)")
  }

  /// A value saved by a module, for the first read only.
  public func former<Value: Decodable>(_ type: Value.Type, forKey key: String, moduleID: String) -> Value? {
    decode(type, "\(prefix).\(moduleID).\(key)")
  }

  private func decode<Value: Decodable>(_ type: Value.Type, _ key: String) -> Value? {
    defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
  }
}
