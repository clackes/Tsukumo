// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

public struct MadeColor: Hashable, Sendable {
  /// "primary", "secondary", "tint" or "#RRGGBB".
  public let name: String
  public static let primary = MadeColor(name: "primary")
  public static let secondary = MadeColor(name: "secondary")
  public static let tint = MadeColor(name: "tint")
}

public enum MadeStyle: String, Hashable, Sendable, CaseIterable { case body, title, big, caption }

/// A piece of a widget, as its script returns it. Tsukumo draws it with its own views.
public indirect enum MadeNode: Hashable, Sendable {
  case row([MadeNode], gap: Double, align: String)
  case column([MadeNode], gap: Double, align: String)
  case text(String, MadeStyle, MadeColor, lines: Int)
  case symbol(String, MadeStyle, MadeColor)
  case gauge(Double, label: String, MadeColor)
  case bar(Double, MadeColor)
  case chart([Double], isLine: Bool, MadeColor)
  case shape(String, size: Double, MadeColor)
  case button(String, symbol: String?, press: String, MadeColor)
  case toggle(Bool, label: String, press: String, MadeColor)
  case link(String, url: URL)
  case spacer
  case divider

  static let nodeLimit = 80
  static let depthLimit = 8

  public init(_ json: JSONValue) throws {
    var reader = MadeNodeReader()
    self = try reader.read(json, at: "draw", depth: 0)
  }

  public var children: [MadeNode] {
    switch self {
    case .row(let nodes, _, _), .column(let nodes, _, _): nodes
    default: []
    }
  }

  /// It and every piece inside it.
  public var all: [MadeNode] { [self] + children.flatMap(\.all) }

  /// What its buttons and toggles send to `press`.
  public var presses: [String] {
    all.compactMap { node in
      switch node {
      case .button(_, _, let press, _), .toggle(_, _, let press, _): press
      default: nil
      }
    }
  }
}

/// Reads the pieces, saying where each mistake is: "draw.column[1].text".
private struct MadeNodeReader {
  var count = 0
  static let kinds: [String: Set<String>] = [
    "row": ["gap", "align"], "column": ["gap", "align"], "text": ["style", "color", "lines"],
    "symbol": ["style", "color"], "gauge": ["label", "color"], "bar": ["color"], "chart": ["kind", "color"],
    "shape": ["size", "color"], "button": ["symbol", "press", "color"], "toggle": ["label", "press", "color"],
    "link": ["url"], "spacer": [], "divider": [],
  ]

  mutating func read(_ json: JSONValue, at path: String, depth: Int) throws -> MadeNode {
    count += 1
    guard count <= MadeNode.nodeLimit else {
      throw MadeWidgetProblem("A widget has at most \(MadeNode.nodeLimit) pieces.")
    }
    guard depth <= MadeNode.depthLimit else { throw MadeWidgetProblem("\(path): pieces are nested too deep.") }
    if let text = json.string { return .text(try short(text, path), .body, .primary, lines: 1) }
    let members = json.object ?? [:]
    let (kind, value) = try kind(of: members, path)
    let path = "\(path).\(kind)"
    return switch kind {
    case "row", "column": try stack(kind, value, members, path, depth)
    case "gauge", "bar", "chart", "shape": try drawing(kind, value, members, path)
    case "button", "toggle", "link": try control(kind, value, members, path)
    case "text": try text(value, members, path)
    case "symbol": .symbol(try name(value, path), try style(members, path), try color(members, path, .tint))
    case "divider": .divider
    default: .spacer
    }
  }

  private func text(_ value: JSONValue, _ members: [String: JSONValue], _ path: String) throws -> MadeNode {
    let text = value.string ?? value.number.map { JSONValue.number($0).text }
    return .text(
      try short(text, path), try style(members, path), try color(members, path, .primary),
      lines: Int(try number(members, "lines", path, 1...8) ?? 1))
  }

  /// The one key that says what it is; the others must be its options.
  private func kind(of members: [String: JSONValue], _ path: String) throws -> (String, JSONValue) {
    guard !members.isEmpty else { throw MadeWidgetProblem("\(path): a piece is an object such as {text: \"Hi\"}.") }
    let found = members.keys.filter { Self.kinds[$0] != nil && !($0 == "symbol" && members["button"] != nil) }
    guard found.count == 1, let kind = found.first, let value = members[kind], let options = Self.kinds[kind] else {
      throw MadeWidgetProblem("\(path): give exactly one of \(Self.kinds.keys.sorted().joined(separator: ", ")).")
    }
    if let extra = members.keys.sorted().first(where: { $0 != kind && !options.contains($0) }) {
      let known = options.isEmpty ? "" : ": it takes \(options.sorted().joined(separator: ", "))"
      throw MadeWidgetProblem("\(path).\(kind) does not take \"\(extra)\"\(known).")
    }
    return (kind, value)
  }

  private mutating func stack(
    _ kind: String, _ value: JSONValue, _ members: [String: JSONValue], _ path: String, _ depth: Int
  ) throws -> MadeNode {
    guard let list = value.array else { throw MadeWidgetProblem("\(path) takes a list of pieces.") }
    var nodes: [MadeNode] = []
    for (index, item) in list.enumerated() where item != .null && item != .bool(false) {
      nodes.append(try read(item, at: "\(path)[\(index)]", depth: depth + 1))
    }
    let align = members["align"]?.string ?? (kind == "row" ? "center" : "start")
    guard ["start", "center", "end"].contains(align) else {
      throw MadeWidgetProblem("\(path): \"align\" is start, center or end.")
    }
    let gap = try number(members, "gap", path, 0...24) ?? (kind == "row" ? 6 : 3)
    return kind == "row" ? .row(nodes, gap: gap, align: align) : .column(nodes, gap: gap, align: align)
  }

  private func drawing(_ kind: String, _ value: JSONValue, _ members: [String: JSONValue], _ path: String) throws
    -> MadeNode
  {
    let color = try color(members, path, .tint)
    if kind == "chart" {
      let points = value.array?.compactMap(\.number) ?? []
      guard points.count == value.array?.count, (1...60).contains(points.count) else {
        throw MadeWidgetProblem("\(path) takes a list of 1 to 60 numbers.")
      }
      let style = members["kind"]?.string ?? "bars"
      guard ["bars", "line"].contains(style) else { throw MadeWidgetProblem("\(path): \"kind\" is bars or line.") }
      return .chart(points, isLine: style == "line", color)
    }
    if kind == "shape" {
      guard let shape = value.string, ["circle", "square", "capsule"].contains(shape) else {
        throw MadeWidgetProblem("\(path) is circle, square or capsule.")
      }
      return .shape(shape, size: try number(members, "size", path, 2...80) ?? 8, color)
    }
    guard let fraction = value.number else { throw MadeWidgetProblem("\(path) takes a number from 0 to 1.") }
    let clamped = min(max(fraction, 0), 1)
    guard kind == "gauge" else { return .bar(clamped, color) }
    return .gauge(clamped, label: try short(members["label"].map { $0.string ?? $0.text } ?? "", path), color)
  }

  private func control(_ kind: String, _ value: JSONValue, _ members: [String: JSONValue], _ path: String) throws
    -> MadeNode
  {
    if kind == "link" {
      guard let text = members["url"]?.string, text.count <= 2000, let url = URL(string: text),
        url.scheme?.lowercased() == "https", url.host() != nil, url.user == nil
      else { throw MadeWidgetProblem("\(path): \"url\" is an https address.") }
      return .link(try short(value.string, path), url: url)
    }
    guard let press = members["press"]?.string, !press.isEmpty, press.count <= 60 else {
      throw MadeWidgetProblem("\(path): \"press\" is the name sent to press().")
    }
    let color = try color(members, path, .tint)
    if kind == "toggle" {
      guard let isOn = value.bool else { throw MadeWidgetProblem("\(path) takes true or false.") }
      return .toggle(isOn, label: try short(members["label"]?.string ?? "", path), press: press, color)
    }
    let title = try short(value.string, path)
    let symbol = try members["symbol"].map { try name($0, path) }
    guard !title.isEmpty || symbol != nil else { throw MadeWidgetProblem("\(path) needs a title or a symbol.") }
    return .button(title, symbol: symbol, press: press, color)
  }

  private func short(_ text: String?, _ path: String) throws -> String {
    guard let text, text.count <= 300 else { throw MadeWidgetProblem("\(path) takes text of at most 300 letters.") }
    return text
  }

  private func name(_ value: JSONValue, _ path: String) throws -> String {
    guard let name = value.string, !name.isEmpty, name.count <= 60 else {
      throw MadeWidgetProblem("\(path): give the name of an SF Symbol.")
    }
    return name
  }

  private func style(_ members: [String: JSONValue], _ path: String) throws -> MadeStyle {
    guard let value = members["style"] else { return .body }
    guard let style = value.string.flatMap(MadeStyle.init) else {
      throw MadeWidgetProblem("\(path): \"style\" is body, title, big or caption.")
    }
    return style
  }

  private func color(_ members: [String: JSONValue], _ path: String, _ usual: MadeColor) throws -> MadeColor {
    guard let value = members["color"] else { return usual }
    guard let name = value.string,
      ["primary", "secondary", "tint"].contains(name) || name.wholeMatch(of: /#[0-9A-Fa-f]{6}/) != nil
    else { throw MadeWidgetProblem("\(path): \"color\" is primary, secondary, tint or \"#RRGGBB\".") }
    return MadeColor(name: name)
  }

  private func number(_ members: [String: JSONValue], _ key: String, _ path: String, _ range: ClosedRange<Double>)
    throws
    -> Double?
  {
    guard let value = members[key] else { return nil }
    guard let number = value.number, range.contains(number) else {
      throw MadeWidgetProblem("\(path): \"\(key)\" goes from \(Int(range.lowerBound)) to \(Int(range.upperBound)).")
    }
    return number
  }
}
