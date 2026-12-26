// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import MadeWidgets
import ModuleKit
import Observation
import SwiftUI

/// A widget made by Claude that the user added, with what it was allowed.
struct AddedWidget: Codable, Equatable, Identifiable, Sendable {
  var widget: MadeWidget
  var hosts: Set<String> = []
  var shortcuts: Set<String> = []
  var id: String { widget.id }

  /// The network is all or nothing: a widget with half its data would only look broken.
  var allowsNetwork: Bool { hosts.isSuperset(of: widget.hosts) }
}

/// One of those widgets at work, the same on every island: its state, its data, and what
/// its script drew. Everything happens because it is on screen or was clicked.
@MainActor
@Observable
final class MadeWidgetLive {
  private(set) var added: AddedWidget
  private(set) var drawings: [WidgetSize: MadeNode] = [:]
  /// What the last drawing or the last press left to say: a drawing that works does not
  /// take away what the press before it said.
  var problem: String? { drawProblem ?? pressProblem }
  private var drawProblem: String?
  private var pressProblem: String?
  /// Goes up when the state, the data or the day changes: the views on screen draw again.
  private(set) var revision = 0
  @ObservationIgnored private(set) var state: JSONValue
  @ObservationIgnored private var data: [String: JSONValue] = [:]
  @ObservationIgnored private var failed: [String] = []
  @ObservationIgnored private var lastRead: Date?
  @ObservationIgnored private var isReading = false
  @ObservationIgnored private var pressing: Task<Void, Never>?
  @ObservationIgnored var onState: ((JSONValue) -> Void)?
  @ObservationIgnored private let runner: any MadeScriptRunner
  @ObservationIgnored private let load: @Sendable (URL, [String]) async throws -> JSONValue
  @ObservationIgnored private let runShortcut: @Sendable (String) async -> Bool

  init(
    _ added: AddedWidget, state: JSONValue = [:], runner: any MadeScriptRunner,
    load: @escaping @Sendable (URL, [String]) async throws -> JSONValue = MadeWebLoader.load,
    runShortcut: @escaping @Sendable (String) async -> Bool = { name in
      await CommandRun.run(URL(fileURLWithPath: "/usr/bin/shortcuts"), ["run", name])?.status == 0
    }
  ) {
    self.added = added
    self.state = state
    self.runner = runner
    self.load = load
    self.runShortcut = runShortcut
  }

  private var script: MadeScript { MadeScript(widget: added.widget, runner: runner) }

  /// Another version, or other permissions. The state stays.
  func update(_ added: AddedWidget) {
    guard added != self.added else { return }
    self.added = added
    if !added.allowsNetwork { data = [:] }
    lastRead = nil
    pressProblem = nil
    changed()
  }

  func changed() { revision += 1 }

  func draw(_ size: WidgetSize) async {
    do {
      let node = try await script.draw(size, state: state, data: data, failed: failed)
      guard !Task.isCancelled else { return }
      if drawings[size] != node { drawings[size] = node }
      if drawProblem != nil { drawProblem = nil }
    } catch {
      guard !Task.isCancelled else { return }
      drawProblem = error.localizedDescription
    }
  }

  /// While it is on screen: its data when old, and a new drawing, every so many minutes.
  func keepFresh() async {
    let pause = Duration.seconds(added.widget.refreshMinutes * 60)
    if await readData() { changed() }
    while (try? await Task.sleep(for: pause, tolerance: pause / 10)) != nil {
      await readData()
      changed()
    }
  }

  /// True when it asked.
  @discardableResult
  func readData() async -> Bool {
    let hosts = added.widget.hosts
    let age = lastRead.map { -$0.timeIntervalSinceNow } ?? .infinity
    guard !hosts.isEmpty, added.allowsNetwork, !isReading, age >= Double(added.widget.refreshMinutes) * 60 * 0.9 else {
      return false
    }
    isReading = true
    defer { isReading = false }
    guard let requests = try? await script.requests(state: state) else { return false }
    var missing: [String] = []
    for (name, url) in requests.sorted(by: { $0.key < $1.key }) {
      // The user may have taken the permission back meanwhile.
      guard added.allowsNetwork, added.widget.hosts == hosts else { return false }
      if let value = try? await load(url, hosts) { data[name] = value } else { missing.append(name) }
    }
    guard !Task.isCancelled, added.allowsNetwork, added.widget.hosts == hosts else {
      if !added.allowsNetwork { data = [:] }
      return false
    }
    failed = missing
    // Tried again soon when nothing came, but not at every opening of the island.
    let retry = Double(added.widget.refreshMinutes) * 60 - 60
    lastRead = missing.isEmpty ? .now : .now.addingTimeInterval(-max(retry, 0))
    return true
  }

  /// One press after the other: two quick clicks count twice.
  func press(_ action: String) {
    let before = pressing
    pressing = Task { [weak self] in
      await before?.value
      await self?.run(action)
    }
  }

  func waitForPresses() async { await pressing?.value }

  private func run(_ action: String) async {
    pressProblem = nil
    do {
      let answer = try await script.press(action, state: state, data: data)
      if answer.state != state {
        state = answer.state
        onState?(state)
      }
      changed()
      if let shortcut = answer.shortcut {
        guard added.shortcuts.contains(shortcut) else {
          pressProblem = String(localized: "Allow this shortcut in Settings, Edge Islands.")
          return
        }
        let runShortcut = runShortcut
        // On its own: a long shortcut does not hold the other buttons.
        Task { [weak self] in
          guard await !runShortcut(shortcut) else { return }
          self?.pressProblem = String(localized: "The shortcut did not finish.")
        }
      }
    } catch {
      pressProblem = error.localizedDescription
    }
  }
}

/// The widget in an island, the notch or the dock.
struct MadeWidgetView: View {
  let size: WidgetSize
  let live: MadeWidgetLive
  let menu: @MainActor () -> [NSMenuItem]
  let openSettings: @MainActor () -> Void
  @Environment(\.widgetPresentation) private var presentation

  private var allow: (() -> Void)? { live.added.allowsNetwork ? nil : { openSettings() } }

  private struct Drawing: Hashable {
    let size: WidgetSize
    let revision: Int
  }

  var body: some View {
    MadeTile(
      widget: live.added.widget, node: live.drawings[size], allow: allow,
      press: { live.press($0) }
    )
    .overlay(alignment: .topTrailing) { badge.padding(10) }
    .overlay {
      // In the dock a right click is the dock's.
      if presentation == .island { Color.clear.rightClickMenu(menu) }
    }
    .task(id: Drawing(size: size, revision: live.revision)) { await live.draw(size) }
    .task(id: live.added) { await live.keepFresh() }
  }

  @ViewBuilder private var badge: some View {
    if let problem = live.problem {
      Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.system(size: 10))
        .help(Text(verbatim: problem)).accessibilityLabel(Text(verbatim: problem))
    } else if !live.added.allowsNetwork {
      Image(systemName: "lock.fill").foregroundStyle(.secondary).font(.system(size: 9))
        .help(Text("Not allowed to read its data. Allow it in Settings, Edge Islands."))
        .accessibilityLabel(Text("Not allowed to read its data"))
    }
  }
}
