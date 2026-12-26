// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

struct IslandsSettingsView: View {
  let module: IslandsModule
  @State private var preferences = EdgePreferences()
  @State private var hotkeys: [EdgeSide: Hotkey] = [:]
  @State private var hotkeyErrors: [EdgeSide: String] = [:]
  private var islandLook: SharedIslandLook { module.context.settings.shared(SharedIslandLook.self) }
  private var widgetLook: SharedWidgetLook { module.context.settings.shared(SharedWidgetLook.self) }

  var body: some View {
    Form {
      Section {
        Toggle("Right edge", isOn: binding(\.right) { module.setEdge(.right, on: $0) })
        if preferences.right { shortcut(.right, title: "Right island shortcut") }
        Toggle("Left edge", isOn: binding(\.left) { module.setEdge(.left, on: $0) })
        if preferences.left { shortcut(.left, title: "Left island shortcut") }
        Toggle("Always visible", isOn: binding(\.pinned) { module.setPinned($0) })
        Toggle("Don't open while typing", isOn: binding(\.waitsForTyping) { module.setWaitsForTyping($0) })
          .disabled(preferences.pinned)
      } header: {
        Text("Edge islands")
      } footer: {
        Text(
          """
          Rest the pointer on the screen edge to open an island, or press its shortcut; while you \
          type, the edge waits until the keys have been still for a moment. At its bottom, \
          Library adds widgets, + adds a page and the gear moves, resizes and removes them; \
          ⌘Z undoes a change while editing. Widgets come from the modules that are on; a click \
          on a clock or a date shows the month.
          """)
      }
      MadeWidgetsSettings(module: module)
      lookSection
      placeSection
      widgetLookSection
      Section {
        HStack {
          Button("Edit the right island") { module.editLayout(.right) }
          Spacer()
          Button("Reset") { module.resetLayout(.right) }
        }
        .disabled(!preferences.right)
        HStack {
          Button("Edit the left island") { module.editLayout(.left) }
          Spacer()
          Button("Reset") { module.resetLayout(.left) }
        }
        .disabled(!preferences.left)
      } header: {
        Text("Widgets on the Edges")
      }
      Section {
        Toggle("Strip beside the notch", isOn: binding(\.strip) { module.setStrip(on: $0) })
        HStack {
          Button("Edit the strip") { module.editStrip() }
          Spacer()
          Button("Reset") { module.resetStrip() }
        }
        .disabled(!preferences.strip)
      } header: {
        Text("Strip")
      } footer: {
        Text(
          """
          A row of widgets under the menu bar, beside the notch, as Swivora's. It comes out with \
          the edge islands and stays while the pointer is on it. It starts with today's date, the \
          week and four world clocks; right-click it to add or edit widgets.
          """)
      }
      Section {
        Button("Add Overview Page") { module.addOverviewPage() }
          .disabled(!preferences.right)
      } header: {
        Text("Overview")
      } footer: {
        Text(
          """
          A new page on the right island, as Swivora's Overview: batteries, today and the coming \
          events, how much you used the Mac, what is playing. Devices comes from Monitor; Up Next \
          and Now Playing work with or without Notch Island; a meeting about to start offers Join.
          """)
      }
      IslandsLayoutFileSection(module: module)
      folderSection
      if let clocks = module.worldClocks { WorldClocksSection(model: clocks) }
    }
    .formStyle(.grouped)
    .navigationTitle(Text("Edge Islands"))
    .onAppear {
      preferences = module.preferences
      hotkeys = module.hotkeys
    }
    .onReceive(NotificationCenter.default.publisher(for: IslandsModule.preferencesChanged)) { _ in
      preferences = module.preferences
      hotkeys = module.hotkeys
    }
  }

  private var lookSection: some View {
    Section {
      IslandLookRows(look: Binding(get: { islandLook.look }, set: { islandLook.look = $0 }))
    } header: {
      Text("Look")
    } footer: {
      Text(
        """
        One look for the edge islands and the strip. The notch has its own, in Notch Island. Colors \
        are darkened when needed, so the text stays readable.
        """)
    }
  }

  private var placeSection: some View {
    Section {
      if preferences.right { heightSlider("Right island's height", side: .right) }
      if preferences.left { heightSlider("Left island's height", side: .left) }
      HStack {
        Button("Swap Left and Right") { module.swapIslands() }
          .disabled(!preferences.right && !preferences.left)
        Spacer()
        Button("Strip Back Beside the Notch") { module.resetStripPlace() }
          .disabled(preferences.stripSpot == StripSpot())
      }
    } header: {
      Text("Place")
    } footer: {
      Text("Press and hold an island, then drag it. On the other edge, the two change places.")
    }
  }

  private var widgetLookSection: some View {
    Section {
      WidgetLookRows(look: Binding(get: { widgetLook.look }, set: { widgetLook.look = $0 }))
      ClockStyleRows(style: Binding(get: { widgetLook.look.clock }, set: { widgetLook.look.clock = $0 }))
    } header: {
      Text("Widgets' Look")
    } footer: {
      Text("The same in the islands, the notch and the dock.")
    }
  }

  private func heightSlider(_ title: LocalizedStringKey, side: EdgeSide) -> some View {
    LabeledContent(title) {
      HStack {
        Text("Top").foregroundStyle(.secondary)
        Slider(
          value: Binding(get: { preferences.position(side) }, set: { module.setPosition($0, for: side) }),
          in: 0...1, step: 0.05
        )
        .frame(minWidth: 160)
        Text("Bottom").foregroundStyle(.secondary)
      }
    }
  }

  private func shortcut(_ side: EdgeSide, title: LocalizedStringKey) -> some View {
    VStack(alignment: .leading, spacing: TsukumoTokens.Spacing.xs) {
      LabeledContent {
        HotkeyRecorder(
          hotkey: Binding(get: { hotkeys[side] }, set: { setHotkey($0, for: side) }),
          onClear: { setHotkey(nil, for: side) }
        )
      } label: {
        Text(title)
      }
      if let error = hotkeyErrors[side] {
        Text(error).font(.caption).foregroundStyle(.red)
      }
    }
  }

  private func setHotkey(_ hotkey: Hotkey?, for side: EdgeSide) {
    hotkeys[side] = hotkey
    hotkeyErrors[side] = module.setHotkey(hotkey, for: side)
  }

  private var folderSection: some View {
    Section {
      LabeledContent {
        Button("Choose…") {
          if let folder = module.folder { FolderPicker.choose(for: folder) }
        }
        .disabled(module.folder == nil)
      } label: {
        Text("Folder widget")
        if let path = module.folder?.folder?.path {
          Text(verbatim: (path as NSString).abbreviatingWithTildeInPath)
        } else {
          Text("No folder chosen")
        }
      }
    } header: {
      Text("Folder")
    } footer: {
      Text("Shows the newest files of the folder; files dropped on the widget are copied into it.")
    }
  }

  private func binding(_ keyPath: WritableKeyPath<EdgePreferences, Bool>, set: @escaping (Bool) -> Void) -> Binding<
    Bool
  > {
    Binding(
      get: { preferences[keyPath: keyPath] },
      set: {
        preferences[keyPath: keyPath] = $0
        set($0)
      })
  }
}
