// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MadeWidgets
import ModuleKit

/// Runs one call of a widget's script; the app does it in the closed helper.
protocol MadeScriptRunner: Sendable {
  func run(_ script: String, call: MadeScriptCall, input: String) async throws -> String
}

/// Client of `WidgetScripts.xpc`. A connection for each call; the helper ends by itself.
struct MadeScriptHelper: MadeScriptRunner {
  func run(_ script: String, call: MadeScriptCall, input: String) async throws -> String {
    // Another widget's script may have ended the helper meanwhile: a second try.
    if let answer = try await Self.once(script, call, input) { return answer }
    if let answer = try await Self.once(script, call, input) { return answer }
    throw MadeWidgetProblem("The script stopped unexpectedly.")
  }

  /// Nil when the helper ended without an answer.
  private static func once(_ script: String, _ call: MadeScriptCall, _ input: String) async throws -> String? {
    let connection = NSXPCConnection(serviceName: MadeScriptService.name)
    connection.remoteObjectInterface = NSXPCInterface(with: MadeScriptXPC.self)
    connection.resume()
    defer { connection.invalidate() }
    let result: Result<String?, MadeWidgetProblem> = await withCheckedContinuation { continuation in
      // XPC calls exactly one of the two: the error handler or the reply.
      let proxy = connection.remoteObjectProxyWithErrorHandler { _ in continuation.resume(returning: .success(nil)) }
      guard let proxy = proxy as? any MadeScriptXPC else { return continuation.resume(returning: .success(nil)) }
      proxy.run(script, call: call.rawValue, input: input) { answer, problem in
        continuation.resume(returning: problem.map { .failure(MadeWidgetProblem($0)) } ?? .success(answer))
      }
    }
    return try result.get()
  }
}

/// A widget's script, called with what it may know.
struct MadeScript: Sendable {
  struct Press: Sendable, Equatable {
    let state: JSONValue
    let shortcut: String?
  }

  static let stateLimit = 16_384
  let widget: MadeWidget
  let runner: any MadeScriptRunner

  func requests(state: JSONValue) async throws -> [String: URL] {
    let answer = try await call(.requests, state: state, extra: [:])
    guard let list = answer.object, list.count <= 4 else {
      throw MadeWidgetProblem("requests() returns an object with at most 4 addresses, by name.")
    }
    return try list.mapValues { address in
      guard let url = address.string.flatMap(URL.init(string:)), MadeWidgetWeb.allows(url, hosts: widget.hosts) else {
        throw MadeWidgetProblem("requests(): \(address.text.prefix(120)) is not an https address on one of \"hosts\".")
      }
      return url
    }
  }

  func draw(
    _ size: WidgetSize, state: JSONValue, data: [String: JSONValue] = [:], failed: [String] = [],
    isPreview: Bool = false
  ) async throws -> MadeNode {
    let answer = try await call(
      .draw, state: state,
      extra: [
        "size": ["columns": .number(Double(size.columns)), "rows": .number(Double(size.rows))],
        "data": .object(data), "failed": .array(failed.map(JSONValue.string)), "preview": .bool(isPreview),
      ])
    return try MadeNode(answer)
  }

  func press(_ action: String, state: JSONValue, data: [String: JSONValue] = [:], isPreview: Bool = false) async throws
    -> Press
  {
    let answer = try await call(
      .press, state: state, extra: ["action": .string(action), "data": .object(data), "preview": .bool(isPreview)])
    guard let members = answer.object, let state = members["state"], state.object != nil,
      Set(members.keys).isSubset(of: ["state", "shortcut"])
    else { throw MadeWidgetProblem("press() returns { state } or { state, shortcut }.") }
    guard state.data.count <= Self.stateLimit else { throw MadeWidgetProblem("The state is larger than 16 KB.") }
    let shortcut = members["shortcut"] == .null ? nil : members["shortcut"]
    if let shortcut, !widget.shortcuts.contains(shortcut.string ?? "") {
      throw MadeWidgetProblem("press(): the shortcut \(shortcut.text) is not in \"shortcuts\".")
    }
    return Press(state: state, shortcut: shortcut?.string)
  }

  private func call(_ call: MadeScriptCall, state: JSONValue, extra: [String: JSONValue]) async throws -> JSONValue {
    var input = extra
    input["state"] = state
    input["now"] = .number((Date.now.timeIntervalSince1970 * 1000).rounded())
    input["language"] = .string(Locale.current.language.languageCode?.identifier ?? "en")
    let answer = try await runner.run(widget.script, call: call, input: JSONValue.object(input).text)
    return try JSONValue(Data(answer.utf8))
  }
}
