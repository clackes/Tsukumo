// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import MadeWidgets
import SwiftUI

/// Settings, Edge Islands: the widgets made by Claude, what each may reach, and how to
/// connect Claude.
struct MadeWidgetsSettings: View {
  let module: IslandsModule
  @State private var copied = false

  var body: some View {
    if let made = module.made {
      Section {
        ForEach(made.offers) { offer in
          LabeledContent {
            Button("Preview…") { module.previewMade(offer) }
          } label: {
            Label {
              Text(verbatim: offer.widget.name)
            } icon: {
              Image(systemName: offer.widget.symbol)
            }
            Text("Waiting for you")
          }
        }
        ForEach(made.added) { row($0, made) }
        if made.added.isEmpty, made.offers.isEmpty { Text("No widgets yet").foregroundStyle(.secondary) }
        if made.exchange.hasBeenUsed { Button("Create with Claude…") { module.createWithClaude() } }
      } header: {
        Text("Widgets by Claude")
      } footer: {
        Text(
          """
          Ask Claude for a widget in your own words. You see it first, and it is added only if you say so. Then it is \
          in every library: islands, notch and dock. To change it, right-click it.
          """)
      }
      connection
    }
  }

  private func row(_ item: AddedWidget, _ made: MadeWidgetsModel) -> some View {
    DisclosureGroup {
      MadePermissionRows(
        widget: item.widget,
        allowsNetwork: Binding(get: { item.allowsNetwork }, set: { made.allow(item.id, network: $0) }),
        allowsShortcut: { name in
          Binding(get: { item.shortcuts.contains(name) }, set: { made.allow(item.id, shortcut: name, isOn: $0) })
        })
      HStack {
        Button("Change with Claude…") { module.changeWithClaude(item.widget) }
        Spacer()
        Button("Delete…", role: .destructive) { module.confirmRemoval(item.widget) }
      }
    } label: {
      Label {
        Text(verbatim: item.widget.name)
      } icon: {
        Image(systemName: item.widget.symbol)
      }
    }
  }

  private var connection: some View {
    Section {
      if let bundle = IslandsModule.claudeExtension {
        LabeledContent("Claude app") {
          Button("Connect…") { NSWorkspace.shared.open(bundle) }.disabled(!ClaudeChat.isInstalled)
        }
      }
      if let command = IslandsModule.claudeCodeCommand {
        LabeledContent {
          Button(copied ? "Copied" : "Copy Command") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command, forType: .string)
            copied = true
          }
        } label: {
          Text("Claude Code")
          Text("Run the command once in Terminal")
        }
      }
    } header: {
      Text("Connect Claude")
    } footer: {
      Text(
        """
        Once, in the one you use. The Claude app asks you to install the Tsukumo extension. It works only on this Mac \
        and can only propose widgets and read the ones Claude made.
        """)
    }
  }
}
