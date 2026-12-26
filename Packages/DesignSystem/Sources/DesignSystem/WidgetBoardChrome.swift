// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// How a board's controls are laid out.
public enum WidgetBoardChrome: Sendable {
  /// One row under the board: edit, page dots, "+" for the library (the strip, the notch).
  case compact
  /// Swivora's edge islands: numbered page dots above the board (Undo beside them while
  /// editing); a gear to edit, the "Library" pill and "+" for a new page under it.
  case island
}

/// The controls under a board, as its `chrome` says.
public struct WidgetBoardFooter: View {
  let model: WidgetBoardModel

  public init(model: WidgetBoardModel) {
    self.model = model
  }

  public static let height: CGFloat = 28

  public var body: some View {
    Group {
      switch model.chrome {
      case .compact: compact
      case .island: island
      }
    }
    .frame(height: Self.height)
  }

  private var compact: some View {
    HStack {
      editButton(symbol: "slider.horizontal.3")
      if model.isEditing, model.canUndo {
        circleButton("arrow.uturn.backward", label: "Undo") { withAnimation(.snappy) { model.undo() } }
          .keyboardShortcut("z", modifiers: .command)
      }
      Spacer()
      if !model.showsLibrary { compactPages }
      Spacer()
      circleButton(model.showsLibrary ? "xmark" : "plus", label: model.showsLibrary ? "Close" : "Add widget") {
        toggleLibrary()
      }
    }
  }

  /// The dots with the page's name, or the name being typed.
  @ViewBuilder private var compactPages: some View {
    if let index = model.renamedPage {
      WidgetPageNameField(model: model, index: index).frame(maxWidth: 160).id(index)
    } else {
      HStack(spacing: 6) {
        if model.hasPages, let name = model.name(ofPage: model.currentPage) {
          Text(verbatim: name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
        }
        WidgetPageDots(model: model, numbered: false).layoutPriority(1)
      }
    }
  }

  /// Undo is in the header: beside the gear it would run into the pill.
  private var island: some View {
    ZStack {
      HStack {
        editButton(symbol: "gearshape.fill")
        Spacer()
        circleButton("plus", label: "New page") { withAnimation(.snappy) { model.addPage() } }
          .disabled(!model.canAddPage)
      }
      Button(action: toggleLibrary) {
        Text(model.showsLibrary ? "Close" : "Library")
          .font(.system(size: 11, weight: .semibold))
          .padding(.horizontal, 14)
          .frame(height: Self.height)
          .background(.white.opacity(model.showsLibrary ? 0.24 : 0.12), in: Capsule())
      }
      .buttonStyle(.plain)
      .help(Text(model.showsLibrary ? "Close" : "Widget library"))
    }
  }

  private func editButton(symbol: String) -> some View {
    circleButton(model.isEditing ? "checkmark" : symbol, label: model.isEditing ? "Done" : "Edit widgets") {
      model.showsLibrary = false
      model.isEditing.toggle()
    }
    .contextMenu {
      if let open = model.openSettings {
        Button("Settings…", action: open)
      }
    }
  }

  private func toggleLibrary() {
    withAnimation(.snappy) { model.showsLibrary.toggle() }
  }

  private func circleButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 12, weight: .semibold))
        .frame(width: Self.height, height: Self.height)
        .background(.white.opacity(0.12), in: Circle())
    }
    .buttonStyle(.plain)
    .help(Text(label))
    .accessibilityLabel(Text(label))
  }
}

/// The row above an edge island's board: the page's title, or Undo while editing; the
/// numbered page dots.
public struct WidgetBoardHeader: View {
  let model: WidgetBoardModel

  public init(model: WidgetBoardModel) {
    self.model = model
  }

  public static let height: CGFloat = 18

  public var body: some View {
    Group {
      if let index = model.renamedPage {
        WidgetPageNameField(model: model, index: index).id(index)
      } else {
        titleAndDots
      }
    }
    .frame(height: Self.height)
  }

  private var titleAndDots: some View {
    HStack(spacing: 4) {
      if model.isEditing, model.canUndo {
        Button {
          withAnimation(.snappy) { model.undo() }
        } label: {
          Label("Undo", systemImage: "arrow.uturn.backward")
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 8)
            .frame(height: Self.height)
            .background(.white.opacity(0.12), in: Capsule())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .keyboardShortcut("z", modifiers: .command)
        .help(Text("Undo"))
      } else if !model.showsLibrary, let title = model.name(ofPage: model.currentPage) {
        Text(verbatim: title)
          .font(.system(size: 12, weight: .semibold))
          .lineLimit(1)
          .frame(minWidth: 48, alignment: .leading)
          .accessibilityAddTraits(.isHeader)
      }
      Spacer(minLength: 0)
      if !model.showsLibrary { WidgetPageDots(model: model).layoutPriority(1) }
    }
  }
}
