// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import SwiftUI

/// A board's pages as the user arranges them: named, moved, removed (DESIGN.md §2.1.12).
/// Each change is one step for ⌘Z.
extension WidgetBoardModel {
  /// The dock's strip has one page: nothing to name or to move.
  public var hasPages: Bool { maxPages > 1 }

  /// The user's name for a page, otherwise the title its host gives it.
  public func name(ofPage index: Int) -> String? {
    guard grid.names.indices.contains(index) else { return nil }
    let name = grid.names[index]
    return name.isEmpty ? pageTitle(index) : name
  }

  /// Shows the page with its name in a text field, in edit mode so the island stays open.
  public func beginRenaming(_ index: Int) {
    guard hasPages, grid.pages.indices.contains(index) else { return }
    showsLibrary = false
    isEditing = true
    page = index
    renamedPage = index
  }

  /// An empty name takes the page back to having none.
  public func rename(_ index: Int, to name: String) {
    var changed = grid
    changed.renamePage(index, to: name)
    commit(changed)
    renamedPage = nil
  }

  public func canMovePage(_ index: Int, by offset: Int) -> Bool {
    grid.pages.indices.contains(index) && grid.pages.indices.contains(index + offset)
  }

  /// Moves a page before or after its neighbours; the page in view stays in view.
  public func movePage(_ index: Int, by offset: Int) {
    guard canMovePage(index, by: offset) else { return }
    let shown = currentPage
    var order = Array(grid.pages.indices)
    order.insert(order.remove(at: index), at: index + offset)
    var changed = grid
    changed.movePage(index, to: index + offset)
    commit(changed)
    page = order.firstIndex(of: shown)
  }

  /// Removes a page with its widgets, in edit mode so that Undo is at hand.
  public func removePage(_ index: Int) {
    guard grid.pages.indices.contains(index) else { return }
    let shown = currentPage
    isEditing = true
    var changed = grid
    changed.removePage(index)
    commit(changed)
    page = min(shown > index ? shown - 1 : shown, grid.pages.count - 1)
  }
}

/// What can be done to a page: from its dot's right click, or from the current dot
/// while editing.
struct WidgetPageActions: View {
  let model: WidgetBoardModel
  let index: Int

  var body: some View {
    Button("Rename…") { model.beginRenaming(index) }
    Button("Move Left") { withAnimation(.snappy) { model.movePage(index, by: -1) } }
      .disabled(!model.canMovePage(index, by: -1))
    Button("Move Right") { withAnimation(.snappy) { model.movePage(index, by: 1) } }
      .disabled(!model.canMovePage(index, by: 1))
    Divider()
    Button("New Page") { withAnimation(.snappy) { model.addPage() } }
      .disabled(!model.canAddPage)
    Button("Remove Page", role: .destructive) { withAnimation(.snappy) { model.removePage(index) } }
  }
}

/// The page's name being typed, in the dots' place: Return or a click elsewhere keeps
/// it, Esc leaves it as it was.
struct WidgetPageNameField: View {
  let model: WidgetBoardModel
  let index: Int
  @State private var name: String
  @FocusState private var isFocused: Bool

  init(model: WidgetBoardModel, index: Int) {
    self.model = model
    self.index = index
    _name = State(initialValue: model.grid.names.indices.contains(index) ? model.grid.names[index] : "")
  }

  var body: some View {
    TextField("Page name", text: $name)
      .textFieldStyle(.plain)
      .font(.system(size: 12, weight: .semibold))
      .padding(.horizontal, 8)
      .frame(height: WidgetBoardHeader.height)
      .background(.white.opacity(0.12), in: Capsule())
      .focused($isFocused)
      .onSubmit { model.rename(index, to: name) }
      .onExitCommand { model.renamedPage = nil }
      .onChange(of: isFocused) {
        if !isFocused, model.renamedPage == index { model.rename(index, to: name) }
      }
      .background(KeyWindow { isFocused = true })
  }
}

/// Gives the keyboard to the panel it is in: the islands take it only when asked.
private struct KeyWindow: NSViewRepresentable {
  let isReady: () -> Void

  func makeNSView(context: Context) -> KeyWindowView {
    let view = KeyWindowView()
    view.isReady = isReady
    return view
  }

  func updateNSView(_ view: KeyWindowView, context: Context) {}
}

private final class KeyWindowView: NSView {
  var isReady: (() -> Void)?

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard window != nil else { return }
    // After the menu that asked for it has closed.
    Task { @MainActor [weak self] in
      self?.window?.makeKey()
      self?.isReady?()
    }
  }
}

/// The dots of the pages shown, the current one white; with more than one page, or while
/// editing, when the current one opens the page's menu. Numbered at the top of an edge
/// island, as Swivora's. More than fit scroll.
public struct WidgetPageDots: View {
  let model: WidgetBoardModel
  let numbered: Bool

  public init(model: WidgetBoardModel, numbered: Bool = true) {
    self.model = model
    self.numbered = numbered
  }

  /// Height of the row the numbered dots sit in.
  public static let height: CGFloat = 14

  public var body: some View {
    let pages = model.shownPages
    if pages.count > 1 || (model.isEditing && model.hasPages) {
      ViewThatFits(in: .horizontal) {
        dots(pages)
        ScrollViewReader { proxy in
          ScrollView(.horizontal) { dots(pages) }
            .scrollIndicators(.never)
            .onAppear { proxy.scrollTo(model.currentPage) }
            .onChange(of: model.currentPage) { withAnimation { proxy.scrollTo(model.currentPage) } }
        }
      }
      .frame(height: Self.height)
    }
  }

  private func dots(_ pages: [Int]) -> some View {
    HStack(spacing: numbered ? 4 : 0) {
      ForEach(Array(pages.enumerated()), id: \.element) { position, index in
        control(position + 1, index: index).id(index)
      }
    }
  }

  @ViewBuilder private func control(_ number: Int, index: Int) -> some View {
    let isCurrent = index == model.currentPage
    let name = model.name(ofPage: index).map { Text(verbatim: $0) } ?? Text("Page \(number)")
    if model.isEditing, isCurrent, model.hasPages {
      Menu {
        WidgetPageActions(model: model, index: index)
      } label: {
        Image(systemName: "ellipsis")
          .font(.system(size: 8, weight: .black))
          .foregroundStyle(.black)
          .frame(width: Self.height + 6, height: Self.height)
          .background(.white, in: Capsule())
      }
      .menuStyle(.button)
      .buttonStyle(.plain)
      .menuIndicator(.hidden)
      .fixedSize()
      .help(Text("Page options"))
      .accessibilityLabel(name)
    } else {
      Button {
        withAnimation(.snappy) { model.page = index }
      } label: {
        dot(number, isCurrent: isCurrent)
      }
      .buttonStyle(.plain)
      .contextMenu { if model.hasPages { WidgetPageActions(model: model, index: index) } }
      .help(name)
      .accessibilityLabel(name)
      .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
  }

  @ViewBuilder private func dot(_ number: Int, isCurrent: Bool) -> some View {
    if numbered {
      Text(verbatim: "\(number)")
        .font(.system(size: 8, weight: .bold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(isCurrent ? Color.black : .white.opacity(0.55))
        .frame(minWidth: Self.height, minHeight: Self.height, maxHeight: Self.height)
        .background(isCurrent ? Color.white : .white.opacity(0.14), in: Capsule())
    } else {
      Circle()
        .fill(isCurrent ? .white : .white.opacity(0.3))
        .frame(width: 6, height: 6)
        // The dot is small: the button takes a larger area, as far as the next dot.
        .padding(3)
        .contentShape(Rectangle())
    }
  }
}
