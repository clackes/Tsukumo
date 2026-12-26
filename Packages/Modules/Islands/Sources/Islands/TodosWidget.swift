// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// One to-do of the To-dos widget.
struct TodoItem: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var title: String
  var isDone = false
}

/// NotchNook's to-dos, beside its Pomodoro: a short list kept as JSON in Application
/// Support, saved shortly after a change, as the note is.
@MainActor
@Observable
final class TodosModel {
  private(set) var items: [TodoItem] {
    didSet { scheduleSave() }
  }
  @ObservationIgnored private var save: Task<Void, Never>?
  @ObservationIgnored private let url: URL

  /// Longer titles are cut: the widget is two cells wide.
  static let maxTitle = 200

  init(url: URL = TodosModel.defaultURL) {
    self.url = url
    items = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([TodoItem].self, from: $0) } ?? []
  }

  static var defaultURL: URL {
    let base =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent("Tsukumo/Islands/todos.json")
  }

  /// What is left to do.
  var remaining: Int { items.count { !$0.isDone } }
  var hasDone: Bool { items.contains { $0.isDone } }

  /// A new to-do at the end; blank text adds nothing.
  func add(_ text: String) {
    let title = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxTitle))
    guard !title.isEmpty else { return }
    items.append(TodoItem(title: title))
  }

  func toggle(_ id: UUID) {
    guard let index = items.firstIndex(where: { $0.id == id }) else { return }
    items[index].isDone.toggle()
  }

  func remove(_ id: UUID) {
    items.removeAll { $0.id == id }
  }

  func clearDone() {
    items.removeAll(where: \.isDone)
  }

  /// Writes now; called on stop so nothing is lost.
  func flush() {
    save?.cancel()
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let data = try? JSONEncoder().encode(items) else { return }
    try? data.write(to: url, options: .atomic)
  }

  private func scheduleSave() {
    save?.cancel()
    save = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(800))
      guard !Task.isCancelled else { return }
      self?.flush()
    }
  }
}

/// The To-dos widget (2×2 and 2×1): a circle to tick each one (the done ones sink to
/// the end), a field to add one and "Clear Done" at 2×2. At 2×1 the first ones left.
/// No scrolling: the widget shows what fits and counts the rest.
struct TodosWidget: View {
  let size: WidgetSize
  let model: TodosModel
  @State private var draft = ""

  var body: some View {
    WidgetTile(symbol: "checklist", title: title, tint: .blue) {
      VStack(alignment: .leading, spacing: 4) {
        list
        if size.rows > 1 { addField }
      }
    }
  }

  private var title: Text {
    model.remaining > 0 ? Text("To-dos · \(model.remaining)") : Text("To-dos")
  }

  /// How many rows fit: four at 2×2 above the field, two at 2×1.
  private var capacity: Int { size.rows > 1 ? 4 : 2 }

  private var shown: [TodoItem] {
    let open = model.items.filter { !$0.isDone }
    let ordered = size.rows > 1 ? open + model.items.filter(\.isDone) : open
    return Array(ordered.prefix(capacity))
  }

  /// The rows not shown, as "+2 more".
  private var hidden: Int {
    (size.rows > 1 ? model.items.count : model.remaining) - shown.count
  }

  @ViewBuilder private var list: some View {
    if shown.isEmpty {
      Text(model.items.isEmpty ? "Nothing to do" : "All done")
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    } else {
      VStack(alignment: .leading, spacing: 3) {
        ForEach(shown) { item in row(item) }
        HStack {
          if hidden > 0 {
            Text("+\(hidden) more")
          }
          Spacer(minLength: 0)
          if size.rows > 1, model.hasDone {
            Button("Clear Done") { model.clearDone() }
              .buttonStyle(.plain)
          }
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }

  private func row(_ item: TodoItem) -> some View {
    Button {
      model.toggle(item.id)
    } label: {
      HStack(alignment: .firstTextBaseline, spacing: 5) {
        Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(item.isDone ? AnyShapeStyle(.blue) : AnyShapeStyle(.secondary))
        Text(verbatim: item.title)
          .strikethrough(item.isDone)
          .foregroundStyle(item.isDone ? .secondary : .primary)
          .lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .font(.system(size: 11.5))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .contextMenu {
      Button("Delete", role: .destructive) { model.remove(item.id) }
    }
    .accessibilityValue(item.isDone ? Text("Done") : Text("Not done"))
  }

  private var addField: some View {
    HStack(spacing: 4) {
      Image(systemName: "plus")
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(.secondary)
      TextField("New to-do", text: $draft)
        .textFieldStyle(.plain)
        .font(.system(size: 11.5))
        .onSubmit {
          model.add(draft)
          draft = ""
        }
    }
    .padding(.horizontal, 6)
    .frame(height: 22)
    .background(.white.opacity(0.1), in: Capsule())
  }
}

extension IslandsModule {
  /// To-dos: one list, one file, shared by every To-dos widget.
  func registerTodosWidget() {
    let todos = TodosModel()
    self.todos = todos
    context.resources.add(.other) { todos.flush() }
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.todos", nameKey: "To-dos", symbol: "checklist", sizes: [.large, .wide],
        moduleID: context.moduleID),
      in: context.resources
    ) { TodosWidget(size: $0, model: todos) }
  }
}
