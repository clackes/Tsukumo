// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The connector's MCP side, one JSON-RPC message per line: revision 2026-07-28, where
/// every request stands alone, and the earlier ones that begin with `initialize`
/// (modelcontextprotocol.io/specification/2026-07-28/basic/versioning).
public struct MadeWidgetServer {
  static let modern = "2026-07-28"
  static let legacy = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
  private static let prefix = "io.modelcontextprotocol/"
  private let exchange: MadeWidgetExchange

  public init(exchange: MadeWidgetExchange) { self.exchange = exchange }

  /// Nil for a notification, which takes no answer.
  public func answer(to line: Data) -> Data? {
    guard let message = try? JSONValue(line) else {
      return error(.null, -32700, "That is not JSON.").data
    }
    guard let id = message["id"], id != .null else { return nil }
    guard let method = message["method"]?.string else { return error(id, -32600, "\"method\" is missing.").data }
    let params = message["params"] ?? [:]
    let version = params["_meta"]?[Self.prefix + "protocolVersion"]?.string
    if let version, version != Self.modern, !Self.legacy.contains(version) {
      let data: JSONValue = [
        "supported": .array(([Self.modern] + Self.legacy).map(JSONValue.string)), "requested": .string(version),
      ]
      return error(id, -32022, "Unsupported protocol version", data: data).data
    }
    switch method {
    case "initialize": return result(id, initialize(params)).data
    case "server/discover": return result(id, discover).data
    case "ping": return result(id, [:]).data
    case "tools/list":
      return result(
        id, ["resultType": "complete", "tools": MadeWidgetGuide.tools, "ttlMs": 3_600_000, "cacheScope": "public"]
      ).data
    case "tools/call": return result(id, call(params)).data
    default: return error(id, -32601, "Unknown method \(method)").data
    }
  }

  private static let info: JSONValue = ["name": "tsukumo", "title": "Tsukumo Widgets", "version": "1.0.0"]

  private func initialize(_ params: JSONValue) -> JSONValue {
    let asked = params["protocolVersion"]?.string ?? ""
    return [
      "protocolVersion": .string(Self.legacy.contains(asked) ? asked : Self.legacy[0]),
      "capabilities": ["tools": [:]], "serverInfo": Self.info, "instructions": .string(MadeWidgetGuide.summary),
    ]
  }

  private var discover: JSONValue {
    [
      "resultType": "complete", "supportedVersions": [.string(Self.modern)], "capabilities": ["tools": [:]],
      "instructions": .string(MadeWidgetGuide.summary), "ttlMs": 3_600_000, "cacheScope": "public",
      "_meta": .object([Self.prefix + "serverInfo": Self.info]),
    ]
  }

  private func call(_ params: JSONValue) -> JSONValue {
    exchange.markUsed()
    let arguments = params["arguments"]?.object ?? [:]
    switch params["name"]?.string {
    case "make_widget": return make(arguments)
    case "list_widgets":
      let list = exchange.readListing()
      let line = { (widget: MadeWidget) in "- \(widget.name) (id: \(widget.id))" }
      let added = list.added.isEmpty ? ["None yet."] : list.added.map(line)
      let waiting = list.waiting.isEmpty ? [] : ["", "Waiting for the user's Add:"] + list.waiting.map(line)
      return content((["Widgets made by Claude:"] + added + waiting).joined(separator: "\n"))
    case "get_widget":
      let list = exchange.readListing()
      guard let widget = (list.waiting + list.added).first(where: { $0.id == arguments["id"]?.string }) else {
        return content("There is no widget with that id. Call list_widgets.", isError: true)
      }
      return content(widget.json.text)
    default: return content("There is no such tool.", isError: true)
    }
  }

  private func make(_ arguments: [String: JSONValue]) -> JSONValue {
    var fields = arguments
    let place = fields.removeValue(forKey: "place")?.string
    let widget: MadeWidget
    do {
      widget = try MadeWidget(.object(fields))
    } catch {
      return content(
        "Not shown to the user yet. Fix this and call make_widget again:\n- \(error.localizedDescription)",
        isError: true)
    }
    do {
      let answer = try exchange.send(.init(widget: widget, place: place))
      if answer.problems.isEmpty {
        return content(
          "The widget passed the checks. Tsukumo is showing the user a preview; it goes on the island only if they "
            + "press Add. The picture shows it with its sample data, in each size.", picture: answer.picture)
      }
      let list = answer.problems.map { "- " + $0 }.joined(separator: "\n")
      return content(
        "Not shown to the user yet. Fix these and call make_widget again with the same id:\n" + list,
        picture: answer.picture, isError: true)
    } catch MadeWidgetExchange.Failure.notOpen {
      return content(
        "Tsukumo did not answer. Ask the user to open Tsukumo and turn on Edge Islands in its settings, then call "
          + "make_widget again.", isError: true)
    } catch {
      return content("Tsukumo took the widget but did not answer. Try again.", isError: true)
    }
  }

  private func content(_ text: String, picture: Data? = nil, isError: Bool = false) -> JSONValue {
    var parts: [JSONValue] = [["type": "text", "text": .string(text)]]
    if let picture {
      parts.append(["type": "image", "data": .string(picture.base64EncodedString()), "mimeType": "image/png"])
    }
    return ["resultType": "complete", "content": .array(parts), "isError": .bool(isError)]
  }

  private func result(_ id: JSONValue, _ value: JSONValue) -> JSONValue {
    ["jsonrpc": "2.0", "id": id, "result": value]
  }

  private func error(_ id: JSONValue, _ code: Int, _ message: String, data: JSONValue? = nil) -> JSONValue {
    var error: [String: JSONValue] = ["code": .number(Double(code)), "message": .string(message)]
    error["data"] = data
    return ["jsonrpc": "2.0", "id": id, "error": .object(error)]
  }
}
