// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import SwiftUI

struct ClipboardSettingsView: View {
  let module: ClipboardModule

  var body: some View {
    Form {
      Section {
        if let history = module.history {
          if history.access != .allowed {
            LabeledContent {
              Button("Allow…") { module.requestAccess() }
            } label: {
              Text("macOS asks before Tsukumo reads what other apps copy.")
            }
          }
          LabeledContent("Copies kept") {
            Text(verbatim: "\(history.entries.count) / \(history.limit)").monospacedDigit()
          }
        }
        if let options = module.options {
          Picker(
            "Keep the last", selection: Binding(get: { options.historySize }, set: { options.historySize = $0 })
          ) {
            ForEach(ClipboardOptions.HistorySize.allCases, id: \.self) { Text($0.title).tag($0) }
          }
          Picker(
            "Keep each copy", selection: Binding(get: { options.retention }, set: { options.retention = $0 })
          ) {
            ForEach(ClipboardOptions.Retention.allCases, id: \.self) { Text($0.title).tag($0) }
          }
        }
        if let history = module.history {
          Button("Clear History", role: .destructive) { history.clear() }
            .disabled(history.entries.isEmpty)
        }
      } footer: {
        Text(
          """
          The latest copies, in a widget for the islands and the Dock and in the Clipboard tab of \
          Tsukumo's menu. The history stays in memory and is gone when Tsukumo quits; images take \
          64 MB at most, the oldest go first. Passwords and other items that apps mark as private are \
          never kept.
          """)
      }
      if let options = module.options {
        ClipboardIgnoredAppsSection(options: options)
        Section {
          Toggle(
            "Search when the tab opens",
            isOn: Binding(get: { options.searchesOnOpen }, set: { options.searchesOnOpen = $0 }))
          Toggle(
            "Close the panel after copying",
            isOn: Binding(get: { options.closesAfterCopy }, set: { options.closesAfterCopy = $0 }))
        } header: {
          Text("Menu Panel")
        } footer: {
          Text(
            """
            In the Clipboard tab of Tsukumo's menu: the cursor can wait in the search field, Return copies \
            the newest match, and the panel can close once a copy is picked so it can be pasted at once.
            """)
        }
        Section {
          Toggle("Clean copied links", isOn: Binding(get: { options.cleansLinks }, set: { options.cleansLinks = $0 }))
        } header: {
          Text("Links")
        } footer: {
          Text(
            """
            Trackers such as utm_source, fbclid or YouTube's si are taken out of a link as soon as it is \
            copied. Only a copy that is just a link is rewritten; a link that comes with an image or a file \
            is left alone. Each link in the Clipboard tab can also be copied clean by hand.
            """)
        }
        Section {
          LabeledContent("Shortcut") {
            HotkeyRecorder(
              hotkey: Binding(get: { options.plainPasteHotkey }, set: { options.plainPasteHotkey = $0 })
            ) { options.plainPasteHotkey = nil }
          }
          if let problem = options.hotkeyProblem {
            Text(verbatim: problem).font(.caption).foregroundStyle(.orange)
          }
        } header: {
          Text("Paste as Plain Text")
        } footer: {
          Text(
            """
            Pastes what you copied without fonts, colours or links, then gives the clipboard its original \
            contents back. It needs Accessibility to press ⌘V for you.
            """)
        }
        Section {
          Picker(
            "Clear the clipboard", selection: Binding(get: { options.clearDelay }, set: { options.clearDelay = $0 })
          ) {
            ForEach(ClipboardOptions.ClearDelay.allCases, id: \.self) { Text($0.title).tag($0) }
          }
          Toggle(
            "Clear it when the screen locks",
            isOn: Binding(get: { options.clearsOnLock }, set: { options.clearsOnLock = $0 }))
        } header: {
          Text("Clearing")
        } footer: {
          Text(
            """
            Empties the clipboard so a copied code or address does not stay there. Tsukumo's history is kept \
            until you clear it.
            """)
        }
      }
    }
    .formStyle(.grouped)
    .navigationTitle(Text("Clipboard"))
  }
}
