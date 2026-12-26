// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

/// The mark of the app in front, of a hidden app or of an app with every window
/// minimised, as DockFix's own indicators for them. Each part left empty follows the
/// open apps' mark: the front app's mark is then 1.5 times as large and opaque, a
/// hidden app's a ring, a minimised app's fainter, as before.
struct DockStateMark: Codable, Equatable, Sendable {
  var style: DockIndicator?
  /// `#RRGGBB`.
  var color: String?
  var opacity: Double?
  /// Against a dot of the usual size, as DockFix's scale.
  var scale: Double?

  static let hiddenDefault = DockStateMark(style: .ring)
}

/// A mark with every part decided, for drawing.
struct DockResolvedMark: Equatable, Sendable {
  var style: DockIndicator
  var color: String?
  var opacity: Double
  var scale: Double
}

extension DockLook {
  /// The mark an open app gets: a hidden app's, else the front app's, else a minimised
  /// app's, else the open apps' own. Pure, so it is tested.
  func mark(front: Bool, hidden: Bool, minimized: Bool) -> DockResolvedMark {
    let base = DockResolvedMark(style: indicator, color: markColor, opacity: markOpacity, scale: markSize)
    if hidden { return Self.resolve(hiddenMark, over: base) }
    if front { return Self.resolve(frontMark, over: base, opacity: 1, scale: DockAppMarks.frontScale * markSize) }
    if minimized {
      return Self.resolve(minimizedMark, over: base, opacity: markOpacity * Self.minimizedMarkShare)
    }
    return base
  }

  /// The mark's colour: its own, or the bar's `ink`, at its opacity.
  func ink(_ mark: DockResolvedMark, over ink: CGColor) -> CGColor {
    let base = mark.color.flatMap { DockColor.cgColor($0) } ?? ink
    return base.copy(alpha: mark.opacity) ?? base
  }

  private static func resolve(
    _ mark: DockStateMark, over base: DockResolvedMark, opacity: Double? = nil, scale: Double? = nil
  ) -> DockResolvedMark {
    DockResolvedMark(
      style: mark.style ?? base.style, color: mark.color.flatMap(DockColor.normalized) ?? base.color,
      opacity: (mark.opacity ?? opacity ?? base.opacity).clamped(to: markOpacityRange),
      scale: (mark.scale ?? scale ?? base.scale).clamped(to: 0.5...3))
  }
}

extension DockIndicator {
  /// Its name in Settings.
  var title: LocalizedStringKey {
    switch self {
    case .dot: "Dot"
    case .ring: "Ring"
    case .bar: "Bar"
    case .plate: "Plate"
    case .card: "Card"
    case .image: "Image"
    case .none: "None"
    }
  }
}

/// Settings → Dock → Looks, under each of the three switches: the state's mark style,
/// opacity and size, "As Open Apps" (empty) by default.
struct DockStateMarkRows: View {
  @Binding var mark: DockStateMark
  /// The mark as drawn now: the sliders start from it.
  let resolved: DockResolvedMark

  var body: some View {
    Picker("Mark", selection: $mark.style) {
      Text("As Open Apps").tag(DockIndicator?.none)
      ForEach(DockIndicator.allCases, id: \.self) { style in
        Text(style.title).tag(DockIndicator?.some(style))
      }
    }
    Toggle("Own opacity and size", isOn: ownLook)
    if mark.opacity != nil {
      DockSlider(
        title: "Opacity", value: Binding(get: { mark.opacity ?? 1 }, set: { mark.opacity = $0 }),
        range: DockLook.markOpacityRange, step: 0.05
      ) {
        Text(verbatim: "\(Int(($0 * 100).rounded()))%")
      }
      DockSlider(
        title: "Size", value: Binding(get: { mark.scale ?? 1 }, set: { mark.scale = $0 }), range: 0.5...3, step: 0.1
      ) {
        Text(verbatim: String(format: "%.1f×", $0))
      }
    }
  }

  /// On, the sliders start from the mark as drawn now; off, it follows the open apps'
  /// mark again.
  private var ownLook: Binding<Bool> {
    Binding(
      get: { mark.opacity != nil },
      set: { own in
        mark.opacity = own ? resolved.opacity : nil
        mark.scale = own ? resolved.scale : nil
      })
  }
}
