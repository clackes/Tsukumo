// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import SwiftUI

/// A question for Claude, typed in an island: Return opens the Claude app on a new chat
/// with the text ready to send.
struct ClaudeChatWidget: View {
  let size: WidgetSize
  @State private var text = ""
  @State private var isInstalled = true

  var body: some View {
    WidgetTile(symbol: "text.bubble", title: Text("New Chat"), tint: .orange) {
      if isInstalled {
        HStack(alignment: size.rows > 1 ? .bottom : .center, spacing: 4) {
          TextField("Ask Claude", text: $text, axis: size.rows > 1 ? .vertical : .horizontal)
            .textFieldStyle(.plain)
            .font(.system(size: 11))
            .lineLimit(size.rows > 1 ? 7 : 1)
            .onSubmit(open)
          Button(action: open) {
            Image(systemName: "arrow.up.circle.fill").font(.system(size: 16)).foregroundStyle(.orange)
          }
          .buttonStyle(.plain)
          .help(Text("Open in Claude"))
          .accessibilityLabel(Text("Open in Claude"))
        }
        .padding(.leading, 8)
        .padding([.trailing, .vertical], 3)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
      } else {
        Text("Needs the Claude app").font(.caption2).foregroundStyle(.secondary)
      }
    }
    .onAppear { isInstalled = ClaudeChat.isInstalled }
  }

  private func open() {
    guard let link = ClaudeChat.link(text), NSWorkspace.shared.open(link) else { return }
    text = ""
  }
}

/// The Claude Code sessions on this Mac, those waiting for an answer first.
struct ClaudeSessionsWidget: View {
  let size: WidgetSize
  let model: ClaudeSessionsModel

  var body: some View {
    WidgetTile(symbol: "terminal", title: Text("Claude Code"), tint: .orange) {
      if let sessions = model.sessions {
        if sessions.isEmpty {
          Text("No sessions").font(.caption2).foregroundStyle(.secondary)
        } else {
          ScrollView {
            LazyVStack(spacing: 2) { ForEach(sessions) { row($0) } }
          }
          .scrollIndicators(.never)
        }
      }
    }
    .overlay(alignment: .topTrailing) {
      Button {
        Task { await model.refresh() }
      } label: {
        Image(systemName: "arrow.clockwise")
          .font(.system(size: 9, weight: .bold))
          .frame(width: 22, height: 22)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .foregroundStyle(.secondary)
      .opacity(model.isReading ? 0.4 : 1)
      .padding(4)
      .help(Text("Refresh"))
      .accessibilityLabel(Text("Refresh"))
    }
    .task { await model.refresh() }
  }

  private func row(_ session: ClaudeSession) -> some View {
    Button {
      ClaudeSessionsModel.showApp(of: session)
    } label: {
      HStack(spacing: 5) {
        Circle().fill(color(session.activity)).frame(width: 6, height: 6)
        Text(verbatim: session.name).font(.system(size: 10, weight: .medium)).lineLimit(1)
        Spacer(minLength: 2)
        Text(title(session.activity)).font(.system(size: 9)).foregroundStyle(.secondary).fixedSize()
      }
      .frame(height: 17)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .allowsHitTesting(session.pid != nil)
    .help(Text(verbatim: session.name))
    .accessibilityElement(children: .combine)
  }

  private func title(_ activity: ClaudeSession.Activity) -> LocalizedStringKey {
    switch activity {
    case .waiting: "Waiting"
    case .working: "Working"
    case .idle: "Idle"
    }
  }

  private func color(_ activity: ClaudeSession.Activity) -> Color {
    switch activity {
    case .waiting: .orange
    case .working: .green
    case .idle: .white.opacity(0.3)
    }
  }
}

extension IslandsModule {
  static let claudeChatID = "islands.claudechat"
  static let claudeSessionsID = "islands.claudesessions"

  /// Other apps' actions through Apple's Shortcuts, and Claude (DESIGN.md §2.1.13).
  func registerConnectedWidgets() {
    let id = context.moduleID
    let settings = context.settings
    let shortcuts = ShortcutsModel(chosen: settings.value(forKey: "appleShortcuts", moduleID: id) ?? [])
    shortcuts.onSave = { list in try? settings.set(list, forKey: "appleShortcuts", moduleID: id) }
    context.resources.add(.other) { shortcuts.stop() }
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.appleshortcuts", nameKey: "Apple Shortcuts", symbol: "square.2.layers.3d",
        sizes: [.wide, .large, .small], moduleID: id),
      in: context.resources
    ) { AppleShortcutsWidget(size: $0, model: shortcuts) }
    context.widgets.register(
      WidgetDescriptor(
        id: Self.claudeChatID, nameKey: "Claude: New Chat", symbol: "text.bubble", sizes: [.wide, .large],
        moduleID: id),
      in: context.resources
    ) { ClaudeChatWidget(size: $0) }
    let sessions = ClaudeSessionsModel()
    context.widgets.register(
      WidgetDescriptor(
        id: Self.claudeSessionsID, nameKey: "Claude Code Sessions", symbol: "terminal", sizes: [.large, .wide],
        moduleID: id),
      in: context.resources
    ) { ClaudeSessionsWidget(size: $0, model: sessions) }
  }
}
