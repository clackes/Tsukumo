// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// What is wrong with a widget, in words Claude can act on.
public struct MadeWidgetProblem: LocalizedError, Hashable, Sendable {
  public let message: String
  public init(_ message: String) { self.message = message }
  public var errorDescription: String? { message }
}

/// A widget made by Claude (DESIGN.md §2.1.14): what it is and may reach, and the
/// script that draws it from ready-made pieces. The script runs in a closed process.
public struct MadeWidget: Codable, Hashable, Sendable, Identifiable {
  public let id: String
  public let name: String
  /// An SF Symbol.
  public let symbol: String
  /// "#RRGGBB".
  public let tint: String
  /// "1x1", "2x1", "2x2", "4x2": columns by rows, the first is the default.
  public let sizes: [String]
  /// How often it is drawn again, and its data read again, while it is on screen.
  public let refreshMinutes: Int
  /// The only web hosts its data may come from.
  public let hosts: [String]
  /// The only shortcuts its buttons may run, by name.
  public let shortcuts: [String]
  public let script: String

  public static let allowedSizes = ["1x1", "2x1", "2x2", "4x2"]
  public static let scriptLimit = 32_768
  public static let nameLimit = 30

  /// Reads and checks a description; the message says what to change.
  public init(_ json: JSONValue) throws {
    guard let members = json.object else { throw MadeWidgetProblem("The widget must be an object.") }
    let known: Set = [
      "id", "name", "symbol", "tint", "sizes", "refreshMinutes", "hosts", "shortcuts", "script",
    ]
    if let extra = members.keys.sorted().first(where: { !known.contains($0) }) {
      throw MadeWidgetProblem(
        "\"\(extra)\" is not a field of a widget. The fields are: \(known.sorted().joined(separator: ", ")).")
    }
    id = try Self.text(members, "id", limit: 40)
    guard id.wholeMatch(of: /[a-z0-9]+(-[a-z0-9]+)*/) != nil else {
      throw MadeWidgetProblem("\"id\" takes lowercase letters, digits and hyphens, such as \"water-counter\".")
    }
    name = try Self.text(members, "name", limit: Self.nameLimit)
    symbol = try Self.text(members, "symbol", limit: 60)
    tint = members["tint"] == nil ? "#5E9EFF" : try Self.text(members, "tint", limit: 7)
    guard tint.wholeMatch(of: /#[0-9A-Fa-f]{6}/) != nil else {
      throw MadeWidgetProblem("\"tint\" is a color such as \"#3B9DFF\".")
    }
    sizes = try Self.list(members, "sizes", limit: 4)
    guard !sizes.isEmpty, sizes.allSatisfy(Self.allowedSizes.contains) else {
      throw MadeWidgetProblem(
        "\"sizes\" takes one or more of \(Self.allowedSizes.joined(separator: ", ")), the default first.")
    }
    hosts = try Self.list(members, "hosts", limit: 4).map { $0.lowercased() }
    if let host = hosts.first(where: { !MadeWidgetWeb.isPublic(host: $0) }) {
      throw MadeWidgetProblem("\"\(host)\" cannot be in \"hosts\": give full public names such as \"api.example.com\".")
    }
    shortcuts = try Self.list(members, "shortcuts", limit: 4)
    if let name = shortcuts.first(where: { $0.hasPrefix("-") }) {
      throw MadeWidgetProblem("The shortcut name \"\(name)\" cannot start with a hyphen.")
    }
    let least = hosts.isEmpty ? 5 : 15
    let minutes = members["refreshMinutes"].map(\.number) ?? 60
    guard let minutes, minutes >= Double(least), minutes <= 1440 else {
      throw MadeWidgetProblem("\"refreshMinutes\" is a number from 5 to 1440, and at least 15 with \"hosts\".")
    }
    refreshMinutes = Int(minutes)
    guard let script = members["script"]?.string, !script.isEmpty else {
      throw MadeWidgetProblem("\"script\" is missing.")
    }
    guard script.utf8.count <= Self.scriptLimit else {
      throw MadeWidgetProblem("\"script\" is longer than \(Self.scriptLimit) bytes.")
    }
    self.script = script
  }

  public var json: JSONValue {
    let list = { (names: [String]) in JSONValue.array(names.map(JSONValue.string)) }
    return [
      "id": .string(id), "name": .string(name), "symbol": .string(symbol), "tint": .string(tint),
      "sizes": list(sizes), "refreshMinutes": .number(Double(refreshMinutes)), "hosts": list(hosts),
      "shortcuts": list(shortcuts), "script": .string(script),
    ]
  }

  /// Saved widgets go through the same checks as new ones.
  public init(from decoder: any Decoder) throws { try self.init(JSONValue(from: decoder)) }
  public func encode(to encoder: any Encoder) throws { try json.encode(to: encoder) }

  private static func text(_ members: [String: JSONValue], _ key: String, limit: Int) throws -> String {
    guard let value = members[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
      throw MadeWidgetProblem("\"\(key)\" is missing or is not text.")
    }
    guard value.count <= limit, !value.contains(where: \.isNewline) else {
      throw MadeWidgetProblem("\"\(key)\" takes one line of at most \(limit) letters.")
    }
    return value
  }

  private static func list(_ members: [String: JSONValue], _ key: String, limit: Int) throws -> [String] {
    guard let value = members[key] else { return [] }
    let items = value.array?.compactMap(\.string) ?? []
    guard let array = value.array, items.count == array.count, items.count <= limit, Set(items).count == items.count,
      items.allSatisfy({ !$0.isEmpty && $0.count <= 100 && !$0.contains(where: \.isNewline) })
    else { throw MadeWidgetProblem("\"\(key)\" is a list of at most \(limit) different names.") }
    return items
  }
}

/// Which addresses a widget may read: https, on the hosts it names, never this Mac or
/// the home network.
public enum MadeWidgetWeb {
  public static func isPublic(host: String) -> Bool {
    let labels = host.split(separator: ".", omittingEmptySubsequences: false)
    guard host.count <= 253, labels.count >= 2, let last = labels.last?.lowercased(),
      labels.allSatisfy({ $0.wholeMatch(of: /[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?/) != nil }),
      last.contains(where: \.isLetter)
    else { return false }
    return !["local", "localhost", "internal", "lan", "home", "arpa", "test", "invalid", "corp", "intranet"].contains(
      last)
      && last.wholeMatch(of: /0[xX].*/) == nil
  }

  public static func allows(_ url: URL, hosts: [String]) -> Bool {
    guard url.scheme?.lowercased() == "https", let host = url.host(percentEncoded: false)?.lowercased() else {
      return false
    }
    return url.user == nil && url.password == nil && (url.port ?? 443) == 443 && url.absoluteString.count <= 2000
      && hosts.contains(host) && isPublic(host: host)
  }
}
