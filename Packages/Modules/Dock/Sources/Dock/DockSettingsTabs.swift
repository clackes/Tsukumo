// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

/// The parts of Settings → Dock.
enum DockSettingsTab: String, CaseIterable {
  case look, behavior, apps, widgets, profiles

  var title: LocalizedStringKey {
    switch self {
    case .look: "Look"
    case .behavior: "Behavior"
    case .apps: "Apps"
    case .widgets: "Widgets"
    case .profiles: "Profiles"
    }
  }
}

/// Look: where the bar is, its size, its magnification and its looks.
extension DockSettingsView {
  @ViewBuilder var look: some View {
    positionSection
    namesSection
    magnificationSection
    DockLooksSection(module: module, preferences: $preferences)
  }

  private var positionSection: some View {
    Section {
      Picker("Position on screen", selection: $preferences.edge) {
        Text("Left").tag(DockEdge.left)
        Text("Bottom").tag(DockEdge.bottom)
        Text("Right").tag(DockEdge.right)
      }
      .pickerStyle(.segmented)
      DockDisplayRow(choice: $preferences.screen)
      slider("Icon size", value: $preferences.iconSize, range: DockSettings.iconSizeRange, step: 1) {
        Text(verbatim: "\(Int($0)) pt")
      }
      slider("Distance from the edge", value: $preferences.distance, range: DockSettings.distanceRange, step: 1) {
        Text(verbatim: "\(Int($0)) pt")
      }
      slider("Position along the edge", value: $preferences.position, range: 0...1, step: 0.05) {
        Self.positionLabel($0)
      }
      Picker("When it is too long", selection: $preferences.overflow) {
        Text("Make the Icons Smaller").tag(DockOverflow.scaleToFit)
        Text("Leave Out What Doesn't Fit").tag(DockOverflow.clip)
        Text("Run Past the Edge").tag(DockOverflow.unbounded)
        Text("Scroll Through It").tag(DockOverflow.scroll)
      }
    } header: {
      Text("Size and Position")
    } footer: {
      Text("Left out, the last items go first; the Trash always stays.")
    }
  }

  private var namesSection: some View {
    Section("Names") {
      Toggle("Show names on hover", isOn: $preferences.showsTitles)
      Picker("Name size", selection: $preferences.titleSize) {
        Text("Small").tag(DockTitleSize.small)
        Text("Medium").tag(DockTitleSize.medium)
        Text("Large").tag(DockTitleSize.large)
      }
      .disabled(!preferences.showsTitles)
    }
  }

  private var magnificationSection: some View {
    Section {
      Toggle("Magnify icons under the pointer", isOn: $preferences.magnifies)
      Group {
        slider("Amount", value: $preferences.amount, range: DockSettings.amountRange, step: 0.05) {
          Text(verbatim: String(format: "%.2f×", $0))
        }
        slider("Reach", value: $preferences.reach, range: DockSettings.reachRange, step: 0.5) {
          Text(verbatim: String(format: "%.1f icons", $0))
        }
      }
      .disabled(!preferences.magnifies)
      Toggle("Bounce apps while they open", isOn: $preferences.bounces)
    } header: {
      Text("Magnification and Motion")
    }
  }
}

/// Behavior: when it shows, what a click does, what comes from Apple's Dock.
extension DockSettingsView {
  @ViewBuilder var behavior: some View {
    hidingSection
    clicksSection
    DockSystemItemsSection(preferences: $preferences)
    systemDockSection
  }

  private var hidingSection: some View {
    Section {
      Picker("In full-screen apps", selection: $preferences.fullScreen) {
        Text("Never").tag(DockFullScreen.never)
        Text("At the Edge").tag(DockFullScreen.atEdge)
        Text("Always").tag(DockFullScreen.always)
      }
      Toggle("Automatically hide and show the Dock", isOn: $preferences.autoHides)
      autoHideSliders
    } header: {
      Text("Showing and Hiding")
    } footer: {
      Text(
        """
        When it hides, the Dock comes back as soon as the pointer reaches the edge of the screen; \
        3 pt matches macOS, and a wider band is easier to reach by accident. \
        In full-screen apps, "At the Edge" keeps it out of sight until then, as Apple's Dock does.
        """)
    }
  }

  private var clicksSection: some View {
    Section {
      clickPicker("Click on the app in use", selection: $preferences.frontAppClick)
      clickPicker("Option-click", selection: $preferences.optionClick)
      clickPicker("Command-click", selection: $preferences.commandClick)
      clickPicker("Shift-click", selection: $preferences.shiftClick)
      Toggle("Bring all windows forward", isOn: $preferences.bringsAllWindows)
      Toggle("Scroll up on an app to show its windows", isOn: $preferences.scrollShowsWindows)
    } header: {
      Text("Clicks and Menus")
    } footer: {
      Text(
        """
        Drag a tile to move it; drag it off the dock or onto the Trash to remove it. Drop files on \
        an app to open them with it, on a folder to move them there (Option copies), on the Trash \
        to throw them away or eject a disk. Drop apps or a folder between tiles to add them. \
        Minimizing needs Accessibility.
        """)
    }
  }

  private func clickPicker(_ title: LocalizedStringKey, selection: Binding<DockClickAction>) -> some View {
    Picker(title, selection: selection) {
      ForEach(DockClickAction.allCases, id: \.self) { action in
        Text(action.title).tag(action)
      }
    }
  }

  private var systemDockSection: some View {
    Section {
      Toggle("Hide Apple's Dock", isOn: $preferences.hidesSystemDock)
      Toggle("Also hide it in full-screen apps", isOn: $preferences.hidesInFullScreen)
        .disabled(!preferences.hidesSystemDock)
      DockSystemDockEdgeRow(preferences: $preferences)
      statusRow
    } header: {
      Text("Apple's Dock")
    } footer: {
      Text(
        """
        Tsukumo hides Apple's Dock with its own settings and puts them back exactly as they were \
        when the Dock module is turned off or Tsukumo quits, also after a crash. Mission Control, \
        ⌘⇥ and Launchpad keep working. In full-screen apps macOS shows Apple's Dock at the bottom \
        edge unless the second option is on. Apple's Dock restarts only while no window is \
        minimized, because a restart puts minimized windows back on screen.
        """)
    }
  }

  @ViewBuilder private var statusRow: some View {
    switch status {
    case .hiddenByAnotherApp:
      LabeledContent {
        Button("Hide It Anyway") {
          module.takeOverSystemDock()
          status = module.systemDockStatus
        }
      } label: {
        Text("Another app already hides Apple's Dock.")
        Text("Quit that app first. If it is not running any more, Tsukumo can take over.")
      }
    case .failed(let reason):
      Text(verbatim: reason).foregroundStyle(.red)
    case .shown, .hidden:
      EmptyView()
    }
  }
}

/// Apps: which are in the bar, the websites beside them, and their menus.
extension DockSettingsView {
  @ViewBuilder var apps: some View {
    appsSection
    DockWebsitesSection(module: module)
    DockAppMenuRows(layout: $preferences.appMenu)
    DockHiddenAppsSection(module: module, hidden: preferences.hiddenApps)
    DockFullScreenAppsSection(module: module, preferences: $preferences)
  }

  private var appsSection: some View {
    Section {
      Button("Use the apps of Apple's Dock again") { module.resetItems() }
      Button("Add Apps from Apple's Dock…") { module.offerSystemDockApps() }
      if DockFixImport.isAvailable {
        Button("Use DockFix's Dock") { dockFixSkipped = module.importDockFix() ?? -1 }
        dockFixNote
      }
    } header: {
      Text("Apps in the Dock")
    } footer: {
      Text(
        """
        Right-click an app to keep it in the dock or remove it. Running apps that are not kept \
        appear between the dividers. Adding the apps of Apple's Dock keeps yours as it is and adds \
        only the ones it lacks, after your apps. DockFix's Dock brings its apps, dividers, spacers, clock, \
        Now Playing and websites, with its look and the settings that match, in place of the dock in use.
        """)
    }
  }

  @ViewBuilder private var dockFixNote: some View {
    switch dockFixSkipped {
    case nil: EmptyView()
    case -1: Text("DockFix's dock could not be read.").foregroundStyle(.secondary)
    case 0: Text("Done.").foregroundStyle(.secondary)
    case let skipped?:
      Text("Done. ^[\(skipped) item](inflect: true) of DockFix's had no match here.").foregroundStyle(.secondary)
    }
  }
}

/// Widgets: which are in the bar, and how players and clocks look there.
extension DockSettingsView {
  @ViewBuilder var widgetsTab: some View {
    widgetsSection
    Section("Now Playing") { DockNowPlayingRows(preferences: $preferences) }
    Section("Clocks") { ClockStyleRows(style: $preferences.clockStyle) }
  }

  private var widgetsSection: some View {
    Section {
      ForEach(widgets) { row in
        widgetRow(row)
      }
      Menu("Add Widget") {
        ForEach(addable) { descriptor in
          Button {
            module.addWidget(descriptor)
            reloadWidgets()
          } label: {
            Label(descriptor.nameKey, systemImage: descriptor.symbol)
          }
        }
      }
      .disabled(addable.isEmpty)
      WidgetLookRows(look: $preferences.widgetLook)
      Picker("Click on a clock, Activity or Now Playing", selection: $preferences.widgetClick) {
        ForEach(DockWidgetClick.allCases, id: \.self) { click in
          Text(click.title).tag(click)
        }
      }
    } header: {
      Text("Widgets")
    } footer: {
      Text(
        """
        The islands offer the same widgets, with the same contents and the same look: what you \
        change here changes there too. They come from the modules that are on. Right-click a \
        widget in the dock to change its width, move it or remove it; every tile's menu can add \
        one. Along a side edge only widgets with a small size are shown. A click on a clock or a \
        date shows the month, on CPU, memory or network Activity, on Now Playing the player, \
        over the widget; a second click closes it.
        """)
    }
  }

  private func widgetRow(_ row: DockModule.WidgetRow) -> some View {
    let allowed = row.descriptor.map { DockWidgets.columnsAllowed($0.sizes) } ?? []
    return HStack(spacing: TsukumoTokens.Spacing.sm) {
      Label {
        Text(verbatim: row.descriptor?.nameKey ?? row.id)
        if row.descriptor == nil {
          Text("Its module is off.")
        }
      } icon: {
        Image(systemName: row.descriptor?.symbol ?? "square.dashed")
      }
      Spacer()
      if allowed.count > 1 { widthPicker(row, allowed: allowed) }
      widgetButtons(row)
    }
    .buttonStyle(.borderless)
  }

  private func widthPicker(_ row: DockModule.WidgetRow, allowed: [Int]) -> some View {
    Picker(
      "Width",
      selection: Binding(
        get: { row.columns },
        set: { columns in
          module.setWidgetColumns(columns, id: row.id)
          reloadWidgets()
        })
    ) {
      ForEach(allowed, id: \.self) { columns in
        Text(verbatim: DockModule.widthTitle(columns)).tag(columns)
      }
    }
    .labelsHidden()
    .fixedSize()
  }

  @ViewBuilder private func widgetButtons(_ row: DockModule.WidgetRow) -> some View {
    Button {
      module.moveWidget(row.id, by: -1)
      reloadWidgets()
    } label: {
      Image(systemName: "chevron.left")
    }
    .help(Text("Move toward the start of the dock"))
    Button {
      module.moveWidget(row.id, by: 1)
      reloadWidgets()
    } label: {
      Image(systemName: "chevron.right")
    }
    .help(Text("Move toward the end of the dock"))
    Button(role: .destructive) {
      module.removeWidget(row.id)
      reloadWidgets()
    } label: {
      Image(systemName: "minus.circle")
    }
    .help(Text("Remove from the dock"))
  }
}
