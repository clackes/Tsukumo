// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI

/// Settings → Dock → Looks: the bar's material, tint, opacity, corners, border, icon
/// shape and open apps' mark, themes, and the icons chosen for apps (phase 5).
struct DockLooksSection: View {
  let module: DockModule
  @Binding var preferences: DockSettings
  @State private var themeError: String?

  var body: some View {
    Section {
      Picker("Material", selection: $preferences.look.style) {
        Text("Glass").tag(DockBarStyle.glass)
        Text("Clear Glass").tag(DockBarStyle.clear)
        Text("Solid").tag(DockBarStyle.solid)
        Text("3D Shelf").tag(DockBarStyle.shelf)
      }
      .pickerStyle(.segmented)
      if preferences.look.style == .shelf, preferences.edge != .bottom {
        Text("The shelf needs the bottom edge. On the sides the bar is glass.").foregroundStyle(.secondary)
      }
      tintRow(\.tint, title: "Tint", none: "No tint")
      if preferences.look.tint != nil {
        tintRow(\.tintEnd, title: "Second tint", none: "One color")
      }
      DockSlider(title: "Opacity", value: $preferences.look.opacity, range: DockLook.opacityRange, step: 0.05) {
        Text(verbatim: "\(Int(($0 * 100).rounded()))%")
      }
      DockSlider(title: "Corners", value: $preferences.look.corners, range: DockLook.cornerRange, step: 1) {
        Text(verbatim: "\(Int($0)) pt")
      }
      Toggle("Border", isOn: $preferences.look.border)
      Toggle("Full width", isOn: $preferences.look.fullWidth)
      Picker("Icons", selection: $preferences.look.alignment) {
        Text("At the Start").tag(DockAlignment.leading)
        Text("In the Middle").tag(DockAlignment.center)
        Text("At the End").tag(DockAlignment.trailing)
      }
      .disabled(!preferences.look.fullWidth)
      DockSlider(title: "Space between icons", value: $preferences.spacing, range: DockSettings.spacingRange, step: 1) {
        Text(verbatim: "\(Int($0)) pt")
      }
      DockSlider(title: "Padding", value: $preferences.padding, range: DockSettings.paddingRange, step: 1) {
        Text(verbatim: "\(Int($0)) pt")
      }
      Picker("Icon shape", selection: $preferences.look.iconShape) {
        Text("The app's own").tag(DockIconShape.system)
        Text("Circle").tag(DockIconShape.circle)
      }
      Picker("Activity Monitor's icon", selection: $preferences.activityIcon) {
        ForEach(DockActivityIcon.allCases, id: \.self) { kind in
          Text(kind.title).tag(kind)
        }
      }
      DockTileCornerRows(look: $preferences.look)
      Picker("Open apps", selection: $preferences.look.indicator) {
        ForEach(DockIndicator.allCases, id: \.self) { style in
          Text(style.title).tag(style)
        }
      }
      if preferences.usesMarkPicture {
        DockMarkPictureRow(module: module, path: $preferences.look.markImage)
      }
      if preferences.look.indicator != .none {
        markRows
      }
      Toggle("Larger mark for the app in front", isOn: $preferences.marksFrontApp)
      if preferences.marksFrontApp {
        DockStateMarkRows(
          mark: $preferences.look.frontMark,
          resolved: preferences.look.mark(front: true, hidden: false, minimized: false))
      }
      Toggle("Fade hidden apps, with a ring", isOn: $preferences.marksHiddenApps)
      if preferences.marksHiddenApps {
        hiddenRows
        DockStateMarkRows(
          mark: $preferences.look.hiddenMark,
          resolved: preferences.look.mark(front: false, hidden: true, minimized: false))
      }
      Toggle("Mark apps with every window minimized", isOn: $preferences.marksMinimizedApps)
      if preferences.marksMinimizedApps {
        minimizedRows
        DockStateMarkRows(
          mark: $preferences.look.minimizedMark,
          resolved: preferences.look.mark(front: false, hidden: false, minimized: true))
      }
      themeRow
      if let themeError {
        Text(verbatim: themeError).foregroundStyle(.red)
      }
    } header: {
      Text("Looks")
    } footer: {
      Text("A theme file keeps these looks, to use again or to share.")
    }
    iconsSection
  }

  /// The open apps' mark's colour, opacity and size, as DockFix's indicator appearance.
  @ViewBuilder private var markRows: some View {
    tintRow(\.markColor, title: "Mark color", none: "Automatic")
    DockSlider(
      title: "Mark opacity", value: $preferences.look.markOpacity, range: DockLook.markOpacityRange, step: 0.05
    ) {
      Text(verbatim: "\(Int(($0 * 100).rounded()))%")
    }
    DockSlider(title: "Mark size", value: $preferences.look.markSize, range: DockLook.markSizeRange, step: 0.1) {
      Text(verbatim: String(format: "%.1f×", $0))
    }
  }

  /// A hidden app's icon: how faded, and whether in grey (DockFix's hidden icon).
  @ViewBuilder private var hiddenRows: some View {
    DockSlider(
      title: "Hidden apps' icons", value: $preferences.hiddenIconOpacity, range: DockSettings.iconOpacityRange,
      step: 0.05
    ) {
      Text(verbatim: "\(Int(($0 * 100).rounded()))%")
    }
    Toggle("Hidden apps in gray", isOn: $preferences.hiddenIconGray)
  }

  /// An app with every window minimised: its icon, as DockFix's minimised icon. Its
  /// mark is fainter by itself.
  @ViewBuilder private var minimizedRows: some View {
    DockSlider(
      title: "Minimized apps' icons", value: $preferences.minimizedIconOpacity, range: DockSettings.iconOpacityRange,
      step: 0.05
    ) {
      Text(verbatim: "\(Int(($0 * 100).rounded()))%")
    }
    Toggle("Minimized apps in gray", isOn: $preferences.minimizedIconGray)
  }

  /// Swatches for `path`: the tint, the two-tone bar's second tint, or the marks' colour.
  private func tintRow(_ path: WritableKeyPath<DockLook, String?>, title: LocalizedStringKey, none: LocalizedStringKey)
    -> some View
  {
    TintRow(
      title, none: none, swatches: DockLook.swatches,
      hex: Binding(get: { preferences.look[keyPath: path] }, set: { preferences.look[keyPath: path] = $0 }))
  }

  private var themeRow: some View {
    HStack {
      Menu("Themes") {
        ForEach(DockLook.presets, id: \.name) { preset in
          Button(preset.name) { preferences.look = preset.look.keepingPicture(of: preferences.look) }
        }
      }
      .fixedSize()
      Spacer()
      Button("Open Theme…") {
        do {
          if let look = try module.chooseTheme() { preferences.look = look.keepingPicture(of: preferences.look) }
          themeError = nil
        } catch {
          themeError = error.localizedDescription
        }
      }
      Button("Save Theme…") { module.exportTheme() }
    }
  }

  @ViewBuilder private var iconsSection: some View {
    Section {
      let changed = preferences.customIcons.keys.sorted()
      if changed.isEmpty {
        Text("No app has an icon of your own.").foregroundStyle(.secondary)
      }
      ForEach(changed, id: \.self) { bundleID in
        iconRow(bundleID)
      }
    } header: {
      Text("Icons")
    } footer: {
      Text(
        """
        Right-click an app or the Trash in the dock and choose Change Icon… to use an image of your own. \
        Tsukumo keeps a copy, so the original can move.
        """)
    }
  }

  private func iconRow(_ bundleID: String) -> some View {
    HStack(spacing: TsukumoTokens.Spacing.sm) {
      if let path = preferences.customIcons[bundleID], let image = NSImage(contentsOfFile: path) {
        Image(nsImage: image).resizable().frame(width: 24, height: 24)
      }
      Text(verbatim: module.appName(bundleID))
      Spacer()
      Button("Change…") {
        if let path = module.pickIcon(bundleID: bundleID) { preferences.customIcons[bundleID] = path }
      }
      Button(bundleID == DockCustomIcons.trashKey ? "Use the Standard Icon" : "Use the App's Own") {
        preferences.customIcons[bundleID] = nil
      }
    }
  }
}

/// A slider with its value beside it, as in the rest of Settings → Dock.
struct DockSlider: View {
  let title: LocalizedStringKey
  @Binding var value: Double
  let range: ClosedRange<Double>
  let step: Double
  let label: (Double) -> Text

  var body: some View {
    LabeledContent {
      HStack(spacing: TsukumoTokens.Spacing.sm) {
        Slider(value: $value, in: range, step: step)
          .frame(minWidth: 160)
        label(value)
          .monospacedDigit()
          .frame(minWidth: 64, alignment: .trailing)
      }
    } label: {
      Text(title)
    }
  }
}
