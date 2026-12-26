// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// DockFix's "window preview controls": which of the close, minimise and full-screen
/// buttons a window's preview shows under the pointer. Pure, so it is tested.
extension DockWindowAction {
  /// Saved or imported names as buttons, in the title bar's order; unknown names
  /// (from a newer version) are left out.
  static func listed(_ names: [String]) -> [DockWindowAction] {
    let wanted = Set(names.compactMap(DockWindowAction.init(rawValue:)))
    return allCases.filter(wanted.contains)
  }

  /// The buttons a card shows: a minimised window can only be closed from there, as
  /// before.
  static func shown(_ controls: [DockWindowAction], minimized: Bool) -> [DockWindowAction] {
    minimized ? controls.filter { $0 == .close } : controls
  }

  var title: LocalizedStringKey {
    switch self {
    case .close: "Close"
    case .minimize: "Minimize"
    case .fullScreen: "Full Screen"
    }
  }
}

/// Settings → Dock → Window Previews: a switch per button.
struct DockPreviewControlsRow: View {
  @Binding var controls: [DockWindowAction]

  var body: some View {
    LabeledContent("Buttons on a window") {
      HStack(spacing: 12) {
        ForEach(DockWindowAction.allCases, id: \.self) { action in
          Toggle(action.title, isOn: binding(for: action)).toggleStyle(.checkbox)
        }
      }
    }
  }

  private func binding(for action: DockWindowAction) -> Binding<Bool> {
    Binding {
      controls.contains(action)
    } set: { isOn in
      let names = controls.map(\.rawValue).filter { $0 != action.rawValue } + (isOn ? [action.rawValue] : [])
      controls = DockWindowAction.listed(names)
    }
  }
}
