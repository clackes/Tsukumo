// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// One of the user's shortcuts, from Apple's Shortcuts app.
struct RunnableShortcut: Codable, Hashable, Identifiable, Sendable {
  let id: String
  let name: String

  /// The lines of `shortcuts list --show-identifiers`: "Name (identifier)".
  static func list(_ output: Data) -> [RunnableShortcut] {
    (String(bytes: output, encoding: .utf8) ?? "").split(separator: "\n").compactMap { line in
      guard line.hasSuffix(")"), let open = line.lastIndex(of: "(") else { return nil }
      let id = String(line[line.index(after: open)...].dropLast())
      let name = line[..<open].trimmingCharacters(in: .whitespaces)
      return UUID(uuidString: id) == nil || name.isEmpty ? nil : RunnableShortcut(id: id, name: name)
    }
  }
}

/// `islands.appleshortcuts` (DESIGN.md §2.1.13): the shortcuts chosen, run with Apple's
/// `shortcuts` command. This is how other apps' actions get into the islands. Nothing
/// runs until a click; the list is read only while choosing.
@MainActor
@Observable
final class ShortcutsModel {
  enum State: Equatable {
    case running
    /// With what the shortcut gave back, when that is text.
    case done(String?)
    case failed
  }

  private(set) var chosen: [RunnableShortcut]
  /// Every shortcut on this Mac; nil until read.
  private(set) var available: [RunnableShortcut]?
  private(set) var states: [String: State] = [:]
  @ObservationIgnored var onSave: (([RunnableShortcut]) -> Void)?
  @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
  @ObservationIgnored private let command: ([String]) async -> CommandRun.Outcome?

  private static let executable = URL(fileURLWithPath: "/usr/bin/shortcuts")

  init(
    chosen: [RunnableShortcut] = [],
    command: @escaping ([String]) async -> CommandRun.Outcome? = { await CommandRun.run(executable, $0) }
  ) {
    self.chosen = chosen
    self.command = command
  }

  func load() async {
    guard let outcome = await command(["list", "--show-identifiers"]), outcome.status == 0 else {
      available = available ?? []
      return
    }
    let list = RunnableShortcut.list(outcome.output)
    available = list
    // Renamed or deleted in Shortcuts since.
    let kept = chosen.compactMap { old in list.first { $0.id == old.id } }
    if !list.isEmpty, kept != chosen { save(kept) }
  }

  func toggle(_ shortcut: RunnableShortcut) {
    let isChosen = chosen.contains { $0.id == shortcut.id }
    save(isChosen ? chosen.filter { $0.id != shortcut.id } : chosen + [shortcut])
  }

  /// Runs it; pressed again while it runs, stops it.
  func run(_ shortcut: RunnableShortcut) {
    let id = shortcut.id
    if let task = tasks.removeValue(forKey: id) {
      task.cancel()
      states[id] = nil
      return
    }
    states[id] = .running
    tasks[id] = Task { [weak self, command] in
      let outcome = await command(["run", id])
      guard !Task.isCancelled, let self else { return }
      self.tasks[id] = nil
      self.states[id] = outcome.map { $0.status == 0 ? .done(Self.text($0.output)) : .failed } ?? .failed
    }
  }

  func stop() {
    tasks.values.forEach { $0.cancel() }
    tasks = [:]
    states = [:]
  }

  private func save(_ list: [RunnableShortcut]) {
    chosen = list
    onSave?(list)
  }

  /// Text as printed; styled text comes as RTF; anything else (a picture) is left out.
  static func text(_ output: Data) -> String? {
    let isRTF = output.starts(with: Data(#"{\rtf"#.utf8))
    let text =
      isRTF ? NSAttributedString(rtf: output, documentAttributes: nil)?.string : String(data: output, encoding: .utf8)
    let line = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return line.isEmpty ? nil : String(line.prefix(300))
  }
}

struct AppleShortcutsWidget: View {
  let size: WidgetSize
  let model: ShortcutsModel
  @State private var isChoosing = false
  @Environment(\.widgetPresentation) private var presentation

  var body: some View {
    WidgetTile(symbol: "square.2.layers.3d", title: Text("Shortcuts"), tint: .pink) {
      ScrollView {
        if isChoosing { choices } else { buttons }
      }
      .scrollIndicators(.never)
      .overlay { if !isChoosing, model.chosen.isEmpty { empty } }
    }
    .overlay(alignment: .topTrailing) {
      // The dock's tile is too small to choose in: it shows what the islands' has.
      if presentation == .island {
        Button {
          withAnimation(.snappy) { isChoosing.toggle() }
        } label: {
          Image(systemName: isChoosing ? "checkmark" : "plus")
            .font(.system(size: 9, weight: .bold))
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .padding(4)
        .help(Text(isChoosing ? "Done" : "Choose shortcuts"))
        .accessibilityLabel(Text(isChoosing ? "Done" : "Choose shortcuts"))
      }
    }
    .task(id: isChoosing) { if isChoosing { await model.load() } }
  }

  private var empty: some View {
    Text(presentation == .island ? "Choose shortcuts with +" : "Choose shortcuts in an island")
      .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
  }

  private var buttons: some View {
    LazyVStack(spacing: 3) {
      ForEach(model.chosen) { shortcut in
        Button {
          model.run(shortcut)
        } label: {
          label(shortcut)
        }
        .buttonStyle(.plain)
        .help(help(shortcut))
      }
    }
  }

  private func label(_ shortcut: RunnableShortcut) -> some View {
    let state = model.states[shortcut.id]
    return HStack(spacing: 4) {
      Text(verbatim: shortcut.name).font(.system(size: 10, weight: .medium)).lineLimit(1)
      Spacer(minLength: 0)
      if case .done(let text?) = state {
        Text(verbatim: text).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
      }
      switch state {
      case .running: Image(systemName: "stop.fill").foregroundStyle(.secondary)
      case .done(nil): Image(systemName: "checkmark").foregroundStyle(.green)
      case .failed: Image(systemName: "exclamationmark").foregroundStyle(.orange)
      default: EmptyView()
      }
    }
    .font(.system(size: 8, weight: .bold))
    .padding(.horizontal, 6)
    .frame(minHeight: size.rows > 1 ? 24 : 20)
    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    .contentShape(Rectangle())
  }

  private func help(_ shortcut: RunnableShortcut) -> Text {
    switch model.states[shortcut.id] {
    case .running: Text("Stop")
    case .done(let text?): Text(verbatim: text)
    case .failed: Text("It did not finish. Open Shortcuts to see why.")
    default: Text(verbatim: shortcut.name)
    }
  }

  @ViewBuilder private var choices: some View {
    if let available = model.available {
      LazyVStack(alignment: .leading, spacing: 2) {
        ForEach(available) { shortcut in
          let isChosen = model.chosen.contains { $0.id == shortcut.id }
          Button {
            model.toggle(shortcut)
          } label: {
            HStack(spacing: 4) {
              Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isChosen ? .pink : .secondary)
              Text(verbatim: shortcut.name).lineLimit(1)
              Spacer(minLength: 0)
            }
            .font(.system(size: 10))
            .frame(height: 18)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(isChosen ? .isSelected : [])
        }
        if available.isEmpty {
          Text("No shortcuts yet. Make one in Apple's Shortcuts app.").font(.caption2).foregroundStyle(.secondary)
        }
      }
    } else {
      ProgressView().controlSize(.small).frame(maxWidth: .infinity)
    }
  }
}
