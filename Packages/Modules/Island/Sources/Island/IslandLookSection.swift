// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import ModuleKit
import SwiftUI

extension IslandLook {
  /// The notch starts black, with corners a little rounder than the edge islands'.
  static let notch = IslandLook(corners: IslandGeometry.expandedCornerRadius)
  static let notchKey = "look"

  /// The saved look. Before it there was a choice between black and glass.
  @MainActor
  static func savedForNotch(in settings: ModuleSettingsStore, moduleID: String) -> IslandLook {
    if let look: IslandLook = settings.value(forKey: notchKey, moduleID: moduleID) { return look }
    guard settings.value(forKey: "glassEnabled", moduleID: moduleID) == true else { return .notch }
    return IslandLook(material: .glass, opacity: 0.45, corners: notch.corners)
  }
}

extension IslandModule {
  func setLook(_ look: IslandLook) {
    model?.look = look.clamped
    try? context.settings.set(look.clamped, forKey: IslandLook.notchKey, moduleID: Self.descriptor.id)
  }
}

/// The island's body. In the notch's own line it is black, to stay one with the camera
/// housing; whatever comes out below has the user's look, fading in from that black.
struct IslandBody: View {
  let shape: IslandShape
  let height: CGFloat
  let notch: NotchMetrics
  let presentation: IslandPresentation
  let look: IslandLook

  /// Closed, or widened beside the notch: always on screen, so never glass.
  static func isInLine(_ presentation: IslandPresentation) -> Bool {
    switch presentation {
    case .collapsed, .compact, .lock: true
    default: false
    }
  }

  /// How tall the black beside a real notch is, and the fade under it from that black to
  /// the look. Nil without a notch: nothing to blend with.
  static func fade(height: CGFloat, notch: NotchMetrics) -> (black: CGFloat, fade: CGFloat)? {
    guard notch.isPhysical else { return nil }
    let black = min(notch.rect.height, height)
    return (black, min((height - black) / 2, 36))
  }

  var body: some View {
    if Self.isInLine(presentation) || look == IslandLook(corners: look.corners) {
      shape.fill(.black)
    } else {
      IslandSurface(shape, look: look)
        .overlay(alignment: .top) {
          // Two plain rectangles cut to the shape together. A single gradient clipped to it
          // was painted again by the processor at every frame.
          if let fade = Self.fade(height: height, notch: notch) {
            VStack(spacing: 0) {
              Color.black.frame(height: fade.black)
              LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: fade.fade)
              Spacer(minLength: 0)
            }
            .frame(height: height)
            .clipShape(shape)
          }
        }
    }
  }
}

/// Settings → Notch Island → Look: the edge islands' choices, for the notch.
struct IslandLookSection: View {
  let model: IslandModel?
  let module: IslandModule

  private var look: Binding<IslandLook> {
    Binding(get: { model?.look ?? .notch }, set: { module.setLook($0) })
  }

  var body: some View {
    let islands = module.context.settings.shared(SharedIslandLook.self)
    Section {
      IslandLookRows(look: look, presetCorners: IslandLook.notch.corners)
      Button("Use the Edge Islands' Look") { module.setLook(islands.look) }
        .disabled(look.wrappedValue == islands.look)
      Toggle(
        "Blur around the open island",
        isOn: Binding(get: { model?.haloEnabled ?? false }, set: { module.setHaloEnabled($0) }))
    } header: {
      Text("Look")
    } footer: {
      Text(
        """
        For the open island and the cards under the notch. The closed island stays black, and the look fades in \
        below it, so everything grows out of the camera housing.
        """)
    }
  }
}
