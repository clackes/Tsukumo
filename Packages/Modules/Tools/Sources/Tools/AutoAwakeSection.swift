// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// Settings → Tools: the rules that keep the Mac awake by themselves.
struct AutoAwakeSection: View {
  @Bindable var autoAwake: AutoAwake

  var body: some View {
    Section {
      Toggle("While connected to power", isOn: $autoAwake.rules.whileOnPower)
      AppListRows(bundleIDs: $autoAwake.rules.apps)
    } header: {
      Text("Keep Awake Automatically")
    } footer: {
      Text(
        """
        Keep Awake turns itself on while one of these apps is open, or while the Mac is connected to \
        power, and off again afterwards. It uses the display setting above. Closing the lid still puts \
        the Mac to sleep.
        """)
    }
  }
}

/// Settings → Tools: apps that quit when their last window closes.
struct QuitOnCloseSection: View {
  @Bindable var quitOnClose: QuitOnClose

  var body: some View {
    Section {
      AppListRows(bundleIDs: $quitOnClose.apps)
      if quitOnClose.status == .needsAccessibility {
        QuitGuardAccessibilityNote()
      }
    } header: {
      Text("Quit on Close")
    } footer: {
      Text(
        """
        These apps quit when you close their last window, as on Windows. A window in another Space \
        or a minimized one keeps the app open, unsaved documents still ask, and nothing quits behind \
        the lock screen. It needs Accessibility; nothing is watched while the list is empty.
        """)
    }
  }
}

/// Settings → Tools: hiding the app in front from its Dock icon.
struct DockClicksSection: View {
  let dockClicks: DockClicks

  var body: some View {
    Section {
      Toggle(
        "Click the app in front to hide it",
        isOn: Binding(get: { dockClicks.isOn }, set: { dockClicks.setOn($0) }))
      if dockClicks.status == .needsAccessibility {
        QuitGuardAccessibilityNote()
      }
    } header: {
      Text("Apple's Dock")
    } footer: {
      Text(
        """
        As on the Windows taskbar: a click on the icon of the app you are using hides it, the next \
        click brings it back. Dragging icons and apps without windows work as usual. It needs \
        Accessibility; clicks are looked at only while this is on, and only near the screen edges. Tsukumo's own Dock \
        has this in Settings → Dock → Behavior.
        """)
    }
  }
}
