// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI

/// The Snippets tab of Tsukumo's panel: every snippet, a click copies its text.
struct SnippetsPanelView: View {
  let store: SnippetStore
  @State private var copied: UUID?

  var body: some View {
    VStack(alignment: .leading, spacing: PanelMetrics.padding) {
      VStack(alignment: .leading, spacing: 6) {
        PanelSectionTitle(Text("Snippets")) {
          Text(verbatim: "\(store.snippets.count)").monospacedDigit()
        }
        .padding(.horizontal, 2)
        PanelRows {
          if store.snippets.isEmpty {
            PanelRow(
              symbol: "text.insert", title: Text("No snippets yet"), caption: Text("Add them in Settings → Snippets."),
              tint: .secondary)
          }
          ForEach(store.snippets) { snippet in
            PanelButtonRow(
              symbol: "text.quote", title: Text(verbatim: snippet.trigger).monospaced(),
              caption: Text(verbatim: Self.preview(snippet.text)), tint: .indigo, action: { copy(snippet) },
              trailing: {
                if copied == snippet.id {
                  Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.green)
                }
              }
            )
            .help(Text("Copy"))
          }
        }
      }
      PanelRows {
        PanelToggleRow(
          symbol: "keyboard", title: Text("Expand while typing"), caption: expansionCaption, tint: .indigo,
          isOn: Binding(get: { store.expandsWhileTyping }, set: { store.expandsWhileTyping = $0 }))
      }
    }
  }

  private var expansionCaption: Text {
    store.needsAccessibility
      ? Text("Tsukumo needs Accessibility for this.").foregroundStyle(.orange)
      : Text("Type a trigger anywhere and it becomes its text.")
  }

  static func preview(_ text: String) -> String {
    String(text.replacingOccurrences(of: "\n", with: " ").prefix(80))
  }

  private func copy(_ snippet: Snippet) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(Snippet.expand(snippet.text), forType: .string)
    withAnimation(.snappy) { copied = snippet.id }
    Task {
      try? await Task.sleep(for: .seconds(1.2))
      if copied == snippet.id { withAnimation(.snappy) { copied = nil } }
    }
  }
}

struct SnippetsSettingsView: View {
  let store: SnippetStore?

  var body: some View {
    Form {
      if let store {
        Section {
          Toggle(
            "Expand while typing",
            isOn: Binding(get: { store.expandsWhileTyping }, set: { store.expandsWhileTyping = $0 }))
          if store.needsAccessibility {
            Text("Tsukumo needs Accessibility for this.").font(.caption).foregroundStyle(.orange)
          }
        } footer: {
          Text(
            """
            Typing a trigger anywhere replaces it with its text, typed in place without touching the \
            clipboard. Tsukumo keeps only the last few characters in memory, as many as the longest \
            trigger, forgets them at every click or app switch, and never reads password fields. \
            Nothing expands while Tsukumo is in front.
            """)
        }
        Section {
          ForEach(Binding(get: { store.snippets }, set: { store.snippets = $0 })) { $snippet in
            SnippetEditor(snippet: $snippet, problem: store.problem(with: snippet)) {
              store.snippets.removeAll { $0.id == snippet.id }
            }
          }
          Button("Add Snippet", systemImage: "plus") {
            store.snippets.append(Snippet(trigger: ";", text: ""))
          }
        } header: {
          Text("Snippets")
        } footer: {
          Text(
            """
            A trigger is two characters or more, without spaces; starting it with ; keeps it out of \
            ordinary words. {{date}}, {{time}} and {{datetime}} become today's date and time.
            """)
        }
      }
    }
    .formStyle(.grouped)
    .navigationTitle(Text("Snippets"))
    .disabled(store == nil)
  }
}

private struct SnippetEditor: View {
  @Binding var snippet: Snippet
  let problem: LocalizedStringKey?
  let remove: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .top) {
        TextField("Trigger", text: $snippet.trigger)
          .font(.body.monospaced())
          .frame(width: 120)
        TextField("Text", text: $snippet.text, axis: .vertical)
          .lineLimit(1...6)
        Button("Remove", systemImage: "minus.circle", role: .destructive, action: remove)
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
      }
      if let problem {
        Text(problem).font(.caption).foregroundStyle(.orange)
      }
    }
  }
}
