// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import SwiftUI

/// Settings → Dock → Profiles: several docks, each with its own apps, widgets and
/// settings, to switch between here or from any tile's menu (phase 5).
struct DockProfilesSection: View {
  let module: DockModule
  @State private var profiles = DockProfiles()
  @State private var newName = ""
  @State private var renaming: UUID?
  @State private var renameText = ""
  @State private var importError: String?

  var body: some View {
    Section {
      ForEach(profiles.list) { profile in
        row(profile)
      }
      if profiles.list.count > 1 {
        Picker(
          "With an external display",
          selection: Binding(
            get: { profiles.withDisplay },
            set: { id in
              module.setDisplayProfile(id)
              reload()
            })
        ) {
          Text("Keep the dock in use").tag(UUID?.none)
          ForEach(profiles.list) { profile in
            Text(verbatim: profile.name).tag(UUID?.some(profile.id))
          }
        }
        DockScheduleRows(module: module, profiles: profiles, reload: reload)
      }
      HStack {
        TextField("New profile", text: $newName, prompt: Text("Name"))
          .onSubmit(add)
        Button("Add", action: add)
      }
      HStack {
        Spacer()
        Button("Import Profile…") {
          do {
            try module.importProfile()
            importError = nil
          } catch {
            importError = error.localizedDescription
          }
          reload()
        }
      }
      if let importError {
        Text(verbatim: importError).foregroundStyle(.red)
      }
    } header: {
      Text("Profiles")
    } footer: {
      Text(
        """
        A new profile starts as a copy of the dock in use. Switching keeps the dock you leave as it \
        was; whether Apple's Dock is hidden stays the same for every profile. Exported profiles \
        leave out the icons you chose. With an external display, the profile chosen comes in when \
        one is connected and the dock it replaced comes back when the last one goes. A time switches \
        to its profile once, when it comes (or at the next start, if Tsukumo was off); a dock chosen \
        by hand meanwhile stays until the next time. New times count from the next one on.
        """)
    }
    .onAppear(perform: reload)
    .onReceive(NotificationCenter.default.publisher(for: DockModule.preferencesChanged)) { _ in reload() }
  }

  private func row(_ profile: DockProfile) -> some View {
    HStack(spacing: TsukumoTokens.Spacing.sm) {
      Image(systemName: profile.id == profiles.active ? "checkmark.circle.fill" : "circle")
        .foregroundStyle(profile.id == profiles.active ? Color.accentColor : Color.secondary)
        .accessibilityHidden(true)
      if renaming == profile.id {
        TextField("Name", text: $renameText)
          .onSubmit {
            module.renameProfile(profile.id, to: renameText)
            renaming = nil
            reload()
          }
      } else {
        Text(verbatim: profile.name)
          .accessibilityAddTraits(profile.id == profiles.active ? .isSelected : [])
      }
      Spacer()
      if profile.id != profiles.active {
        Button("Use") {
          module.switchProfile(profile.id)
          reload()
        }
      }
      Menu {
        Button("Rename") {
          renameText = profile.name
          renaming = profile.id
        }
        Button("Export…") { module.exportProfile(profile.id) }
        if profile.id != profiles.active {
          Button("Delete", role: .destructive) {
            module.removeProfile(profile.id)
            reload()
          }
        }
      } label: {
        Image(systemName: "ellipsis.circle")
          .accessibilityLabel(Text(verbatim: "\(profile.name) options"))
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .help(Text(verbatim: "\(profile.name) options"))
    }
  }

  private func add() {
    module.addProfile(named: newName)
    newName = ""
    reload()
  }

  private func reload() {
    profiles = module.profiles
  }
}
