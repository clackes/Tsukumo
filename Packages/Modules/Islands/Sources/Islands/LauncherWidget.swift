// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import SwiftUI

extension LauncherTab {
  var title: LocalizedStringKey {
    switch self {
    case .recents: "Recents"
    case .pinned: "Pinned"
    case .workspaces: "Workspaces"
    }
  }
}

/// The launcher, a page of its own on an edge island (DESIGN.md §2.1.7): search,
/// Recents, Pinned and Workspaces, as Swivora's left edge. It sits on the island's
/// black without a tile behind it.
struct LauncherWidget: View {
  let size: WidgetSize
  @Bindable var model: LauncherModel
  @State private var isTargeted = false

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      LauncherSearchField(model: model)
      if model.query.isEmpty { tabs }
      ScrollView(.vertical) {
        LazyVStack(alignment: .leading, spacing: 1) {
          if !model.query.isEmpty {
            results
          } else {
            switch model.tab {
            case .recents: recents
            case .pinned: pinned
            case .workspaces: workspaces
            }
          }
        }
      }
      .scrollIndicators(.never)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .overlay {
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(.blue, lineWidth: 2)
        .opacity(isTargeted ? 1 : 0)
    }
    // Files, folders or apps dropped here are pinned.
    .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
      for provider in providers {
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
          guard let url else { return }
          Task { @MainActor in model.pin([url]) }
        }
      }
      return true
    }
    .environment(\.colorScheme, .dark)
    .onAppear { model.viewerAppeared() }
    .onDisappear { model.viewerDisappeared() }
  }

  private var tabs: some View {
    HStack(spacing: 3) {
      ForEach(LauncherTab.allCases, id: \.self) { tab in
        Button {
          model.tab = tab
        } label: {
          // As wide as its word: equal thirds cut "Workspaces" short (seen live, 22 Dec 2026).
          Text(tab.title)
            .font(.system(size: 9.5, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 6)
            .frame(height: 19)
            .background(.white.opacity(model.tab == tab ? 0.22 : 0.07), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.tab == tab ? .isSelected : [])
      }
    }
  }

  @ViewBuilder private var recents: some View {
    if model.recents.isEmpty {
      LauncherHint(text: "Apps and files you use appear here.")
    }
    ForEach(model.recents) { app in
      LauncherAppRow(app: app, model: model, expandable: true)
      if model.expanded.contains(app.path) {
        ForEach(app.documents) { document in
          LauncherDocumentRow(document: document, app: app, model: model)
        }
      }
    }
  }

  @ViewBuilder private var pinned: some View {
    let paths = model.pinned
    if paths.isEmpty {
      LauncherHint(text: "Right-click an app or a file to pin it, or drop files here.")
    }
    ForEach(paths, id: \.self) { path in
      LauncherPathRow(path: path, model: model)
    }
  }

  @ViewBuilder private var workspaces: some View {
    if model.saved.workspaces.isEmpty {
      LauncherHint(text: "A workspace opens several apps at once.")
    }
    ForEach(model.saved.workspaces) { workspace in
      LauncherWorkspaceRow(workspace: workspace, model: model)
    }
    Button {
      model.saveOpenApps()
    } label: {
      Label("Save Open Apps", systemImage: "plus")
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
        .frame(height: 24)
    }
    .buttonStyle(.plain)
  }

  @ViewBuilder private var results: some View {
    if model.results.apps.isEmpty, model.results.documents.isEmpty {
      LauncherHint(text: "No results.")
    }
    ForEach(model.results.apps) { app in
      LauncherAppRow(app: app, model: model, expandable: false)
    }
    if !model.results.documents.isEmpty {
      Text("Files")
        .font(.system(size: 9.5, weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.top, 6)
        .padding(.horizontal, 4)
      ForEach(model.results.documents) { document in
        LauncherPathRow(path: document.path, model: model)
      }
    }
  }
}

private struct LauncherSearchField: View {
  @Bindable var model: LauncherModel

  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.secondary)
      TextField("Search", text: $model.query)
        .textFieldStyle(.plain)
        .font(.system(size: 11))
        .onSubmit { model.openFirstResult() }
        .onExitCommand { model.query = "" }
      if !model.query.isEmpty {
        Button {
          model.query = ""
        } label: {
          Image(systemName: "xmark.circle.fill").font(.system(size: 10))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel(Text("Clear"))
      }
    }
    .padding(.horizontal, 8)
    .frame(height: 24)
    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
  }
}

private struct LauncherHint: View {
  let text: LocalizedStringKey

  var body: some View {
    Text(text)
      .font(.system(size: 10.5))
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
      .padding(4)
  }
}

/// A row's look: icon, name, and a light highlight under the pointer.
private struct LauncherRowLabel: View {
  let icon: NSImage
  let name: String
  var iconSize: CGFloat = 16
  var fontSize: CGFloat = 11

  var body: some View {
    HStack(spacing: 6) {
      Image(nsImage: icon)
        .resizable()
        .frame(width: iconSize, height: iconSize)
      Text(verbatim: name)
        .font(.system(size: fontSize))
        .lineLimit(1)
        .truncationMode(.middle)
      Spacer(minLength: 0)
    }
    .contentShape(Rectangle())
  }
}

private struct LauncherHighlight: ViewModifier {
  @State private var isHovering = false

  func body(content: Content) -> some View {
    content
      .padding(.horizontal, 4)
      .frame(height: 24)
      .background(
        .white.opacity(isHovering ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous)
      )
      .onHover { isHovering = $0 }
  }
}

private struct LauncherAppRow: View {
  let app: LauncherApp
  let model: LauncherModel
  let expandable: Bool

  var body: some View {
    HStack(spacing: 4) {
      Button {
        model.open(app.path)
      } label: {
        LauncherRowLabel(icon: model.icon(app.path), name: app.name)
      }
      .buttonStyle(.plain)
      .help(Text(verbatim: app.name))
      if expandable, !app.documents.isEmpty {
        let isOpen = model.expanded.contains(app.path)
        Button {
          withAnimation(.snappy(duration: 0.2)) {
            if isOpen { model.expanded.remove(app.path) } else { model.expanded.insert(app.path) }
          }
        } label: {
          HStack(spacing: 2) {
            Text(verbatim: "\(app.documents.count)")
            Image(systemName: isOpen ? "chevron.down" : "chevron.right")
          }
          .font(.system(size: 9.5, weight: .semibold))
          .foregroundStyle(.secondary)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(isOpen ? "Hide files" : "Show files"))
      }
    }
    .modifier(LauncherHighlight())
    .rightClickMenu { model.menu(for: app.path) }
    .modifier(LauncherItemActions(path: app.path, model: model))
  }
}

private struct LauncherDocumentRow: View {
  let document: LauncherDocument
  let app: LauncherApp
  let model: LauncherModel

  var body: some View {
    Button {
      model.open(document, with: app)
    } label: {
      LauncherRowLabel(icon: model.icon(document.path), name: document.name, iconSize: 13, fontSize: 10.5)
        .padding(.leading, 16)
    }
    .buttonStyle(.plain)
    .help(Text(verbatim: document.name))
    .modifier(LauncherHighlight())
    .rightClickMenu { model.menu(for: document.path) }
    .modifier(LauncherItemActions(path: document.path, model: model))
    .onDrag { NSItemProvider(contentsOf: URL(fileURLWithPath: document.path)) ?? NSItemProvider() }
  }
}

private struct LauncherPathRow: View {
  let path: String
  let model: LauncherModel

  var body: some View {
    Button {
      model.open(path)
    } label: {
      LauncherRowLabel(icon: model.icon(path), name: model.name(path))
    }
    .buttonStyle(.plain)
    .help(Text(verbatim: model.name(path)))
    .modifier(LauncherHighlight())
    .rightClickMenu { model.menu(for: path) }
    .modifier(LauncherItemActions(path: path, model: model))
    .onDrag { NSItemProvider(contentsOf: URL(fileURLWithPath: path)) ?? NSItemProvider() }
  }
}

/// The right-click menu's actions for VoiceOver, which does not see that menu.
private struct LauncherItemActions: ViewModifier {
  let path: String
  let model: LauncherModel

  func body(content: Content) -> some View {
    content
      .accessibilityAction(named: Text(model.isPinned(path) ? "Unpin" : "Pin")) { model.togglePin(path) }
      .accessibilityAction(named: Text("Show in Finder")) { model.showInFinder(path) }
  }
}

private struct LauncherWorkspaceRow: View {
  let workspace: LauncherWorkspace
  let model: LauncherModel
  @State private var name = ""
  @FocusState private var isFocused: Bool

  var body: some View {
    HStack(spacing: 6) {
      ZStack(alignment: .leading) {
        ForEach(Array(workspace.apps.prefix(3).enumerated()), id: \.offset) { index, path in
          Image(nsImage: model.icon(path))
            .resizable()
            .frame(width: 16, height: 16)
            .offset(x: CGFloat(index) * 7)
        }
      }
      .frame(width: 30, alignment: .leading)
      if model.renaming == workspace.id {
        TextField("Name", text: $name)
          .textFieldStyle(.plain)
          .font(.system(size: 11))
          .focused($isFocused)
          .onAppear {
            name = workspace.name
            isFocused = true
          }
          .onSubmit { model.renameWorkspace(workspace.id, to: name) }
          .onExitCommand { model.renaming = nil }
      } else {
        Button {
          model.open(workspace)
        } label: {
          HStack {
            Text(verbatim: workspace.name).font(.system(size: 11)).lineLimit(1)
            Spacer(minLength: 0)
            Text(verbatim: "\(workspace.apps.count)").font(.system(size: 9.5, weight: .semibold))
              .foregroundStyle(.secondary)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Open \(workspace.name)"))
      }
    }
    .modifier(LauncherHighlight())
    .rightClickMenu { model.menu(for: workspace) }
    .accessibilityAction(named: Text("Rename")) { model.renaming = workspace.id }
    .accessibilityAction(named: Text("Delete")) { model.removeWorkspace(workspace.id) }
  }
}
