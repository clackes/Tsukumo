// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import SwiftUI

/// Settings → Dock → Badges and Windows (phase 4): what is read from Apple's hidden
/// Dock, and the Accessibility it needs.
struct DockSystemItemsSection: View {
  @Binding var preferences: DockSettings
  @State private var isTrusted = AXIsProcessTrusted()

  var body: some View {
    Section {
      Toggle("Show badges", isOn: $preferences.showsBadges)
      if preferences.showsBadges {
        Picker("Badge", selection: $preferences.badgeStyle) {
          Text("Count").tag(DockBadgeStyle.count)
          Text("Dot").tag(DockBadgeStyle.dot)
        }
        if preferences.badgeStyle == .count {
          Picker("Count up to", selection: $preferences.badgeCap) {
            Text(verbatim: "9").tag(DockBadgeCap.nine)
            Text(verbatim: "99").tag(DockBadgeCap.ninetyNine)
            Text(verbatim: "999").tag(DockBadgeCap.nineHundred)
            Text("No limit").tag(DockBadgeCap.unlimited)
          }
        }
        Picker("Corner", selection: $preferences.badgeCorner) {
          Text("Automatic").tag(DockBadgeCorner.automatic)
          Text("Top Right").tag(DockBadgeCorner.topTrailing)
          Text("Top Left").tag(DockBadgeCorner.topLeading)
          Text("Bottom Right").tag(DockBadgeCorner.bottomTrailing)
          Text("Bottom Left").tag(DockBadgeCorner.bottomLeading)
        }
        DockSlider(title: "Size", value: $preferences.badgeScale, range: DockSettings.badgeScaleRange, step: 0.1) {
          Text(verbatim: "\(Int(($0 * 100).rounded()))%")
        }
        Picker("Color", selection: $preferences.badgeColor) {
          Text("Red").tag(String?.none)
          ForEach(DockBadgeLook.colors, id: \.1) { name, hex in
            Text(LocalizedStringKey(name)).tag(String?.some(hex))
          }
        }
        Toggle("Outline", isOn: $preferences.badgeBorder)
        Toggle("Bounce when a badge grows", isOn: $preferences.badgeBounces)
      }
      Toggle("Show minimized windows beside the Trash", isOn: $preferences.showsMinimizedWindows)
      Toggle("Show open disk images beside the Trash", isOn: $preferences.showsDiskImages)
      if !isTrusted, preferences.showsBadges || preferences.showsMinimizedWindows {
        LabeledContent {
          Button("Allow…") {
            Task { isTrusted = await PermissionBroker().request(.accessibility) == .granted }
          }
        } label: {
          Text("Tsukumo needs Accessibility to read them.")
        }
      }
    } header: {
      Text("Badges and Windows")
    } footer: {
      Text(
        """
        Badges and minimized windows come from Apple's Dock, which keeps running hidden. Above \
        the limit a count shows a plus. With \
        "Minimize windows into application icon" on in System Settings, windows go into their \
        app's icon instead. Drop a disk image on the Trash to eject it. Calendar and Clock show \
        today's date and the time.
        """)
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      isTrusted = AXIsProcessTrusted()
    }
    DockPreviewsSection(preferences: $preferences)
  }
}

/// Settings → Dock → Window Previews (phase 5), and the Screen Recording they need. The
/// button is the only place that asks for it.
struct DockPreviewsSection: View {
  @Binding var preferences: DockSettings
  @State private var isAllowed = DockPreviews.isAllowed

  var body: some View {
    Section {
      Toggle("Show window previews", isOn: $preferences.showsPreviews)
      if preferences.showsPreviews {
        DockSlider(
          title: "Delay before they show", value: $preferences.previewDelay, range: DockSettings.previewDelayRange,
          step: 0.1
        ) {
          $0 < 0.05 ? Text("None") : Text(verbatim: String(format: "%.1f s", $0))
        }
        DockPreviewControlsRow(controls: $preferences.previewControls)
      }
      if preferences.showsPreviews, !isAllowed {
        LabeledContent {
          Button("Allow…") {
            Task { isAllowed = await PermissionBroker().request(.screenRecording) == .granted }
          }
        } label: {
          Text("Previews need Screen Recording.")
          Text("macOS may ask to reopen Tsukumo after you allow it.")
        }
      }
    } header: {
      Text("Window Previews")
    } footer: {
      Text(
        """
        Rest the pointer on a running app to see its windows on this desktop; click one to bring \
        it forward. The pictures are taken only then, kept while they show and never saved. \
        macOS asks from time to time to confirm that Tsukumo may still record the screen.
        """)
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      isAllowed = DockPreviews.isAllowed
    }
  }
}
