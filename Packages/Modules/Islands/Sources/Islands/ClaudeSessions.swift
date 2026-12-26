// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Darwin
import Foundation
import Observation

/// A Claude Code session, as `claude agents --json` lists it. Every field may be missing:
/// the command is a preview and may change.
struct ClaudeSession: Identifiable, Equatable, Sendable {
  enum Activity: Int, Comparable, Sendable {
    case waiting, working, idle
    static func < (one: Self, other: Self) -> Bool { one.rawValue < other.rawValue }
  }

  let id: String
  let name: String
  let activity: Activity
  let pid: pid_t?

  /// The sessions, those waiting for the user first; none when the output is not a list
  /// this version knows.
  static func list(_ output: Data) -> [ClaudeSession] {
    let entries = (try? JSONDecoder().decode([ClaudeSessionEntry].self, from: output)) ?? []
    var seen = Set<String>()
    return entries.compactMap { entry -> ClaudeSession? in
      guard let id = entry.sessionId ?? entry.id, seen.insert(id).inserted else { return nil }
      let folder = entry.cwd.map { URL(fileURLWithPath: $0).lastPathComponent }
      let name = [entry.name, folder, id].lazy.compactMap { $0 }.first { !$0.isEmpty } ?? id
      return ClaudeSession(id: id, name: name, activity: activity(entry), pid: entry.pid)
    }
    .enumerated().sorted { ($0.element.activity, $0.offset) < ($1.element.activity, $1.offset) }.map(\.element)
  }

  private static func activity(_ entry: ClaudeSessionEntry) -> Activity {
    if entry.state == "blocked" || entry.status == "waiting" { return .waiting }
    return entry.state == "working" || entry.status == "busy" ? .working : .idle
  }
}

private struct ClaudeSessionEntry: Decodable {
  var id: String?
  var sessionId: String?
  var name: String?
  var cwd: String?
  var state: String?
  var status: String?
  var pid: Int32?

  enum CodingKeys: CodingKey { case id, sessionId, name, cwd, state, status, pid }

  init(from decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    id = try? fields.decode(String.self, forKey: .id)
    sessionId = try? fields.decode(String.self, forKey: .sessionId)
    name = try? fields.decode(String.self, forKey: .name)
    cwd = try? fields.decode(String.self, forKey: .cwd)
    state = try? fields.decode(String.self, forKey: .state)
    status = try? fields.decode(String.self, forKey: .status)
    pid = try? fields.decode(Int32.self, forKey: .pid)
  }
}

/// `islands.claudesessions` (DESIGN.md §2.1.13): read when the widget appears and when
/// the user asks, never on a schedule. Claude Code missing, or answering something else,
/// is the same as no sessions.
@MainActor
@Observable
final class ClaudeSessionsModel {
  /// Nil until the first reading.
  private(set) var sessions: [ClaudeSession]?
  private(set) var isReading = false
  @ObservationIgnored private let read: () async -> Data?

  init(read: @escaping () async -> Data? = ClaudeSessionsModel.readFromClaudeCode) {
    self.read = read
  }

  func refresh() async {
    guard !isReading else { return }
    isReading = true
    let output = await read()
    isReading = false
    sessions = output.map(ClaudeSession.list) ?? []
  }

  /// Where Claude Code's installers put it: an app does not have the shell's PATH.
  nonisolated static let places = [".local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]

  nonisolated static func readFromClaudeCode() async -> Data? {
    let home = FileManager.default.homeDirectoryForCurrentUser
    let found = places.map { URL(fileURLWithPath: $0, relativeTo: home) }
      .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    guard let found else { return nil }
    let outcome = await CommandRun.run(found, ["agents", "--json"], limit: .seconds(10))
    return outcome?.status == 0 ? outcome?.output : nil
  }

  /// Brings forward the app the session runs in: a terminal, an editor, Claude.
  static func showApp(of session: ClaudeSession) {
    var pid = session.pid ?? 0
    // Up to the first app among its parents.
    for _ in 0..<16 where pid > 1 {
      if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular {
        app.activate()
        return
      }
      pid = parent(of: pid)
    }
  }

  static func parent(of pid: pid_t) -> pid_t {
    var info = kinfo_proc()
    var length = MemoryLayout<kinfo_proc>.stride
    var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&name, UInt32(name.count), &info, &length, nil, 0) == 0, length > 0 else { return 0 }
    return info.kp_eproc.e_ppid
  }
}

/// A new chat in the Claude app, by its documented link: the text is there to read and
/// send, Tsukumo sends nothing.
enum ClaudeChat {
  /// The app cuts longer text at about 14,000 letters.
  static let limit = 14_000

  static func link(_ text: String) -> URL? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit)
    // Stricter than a query needs: "+", "&" and "=" are part of the text.
    let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    let query = text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    return URL(string: "claude://claude.ai/new" + (query.isEmpty ? "" : "?q=" + query))
  }

  @MainActor static var isInstalled: Bool {
    link("").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) } != nil
  }
}
