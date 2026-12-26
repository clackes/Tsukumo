// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import ModuleKit
import Observation
import SwiftUI

/// What an edge island and the strip are made of: one look for all of them, chosen as
/// the dock's is (a material, a colour, an opacity, corners, a border). The notch has a
/// look of the same kind, kept by its own module.
public struct IslandLook: Codable, Equatable, Sendable {
  /// Solid stays the same over anything; the two glasses show and bend what is behind.
  public enum Material: String, Codable, CaseIterable, Sendable {
    case solid, glass, clear
  }

  public static let opacityRange: ClosedRange<Double> = 0...1
  /// The widgets' text is white: under this a solid island would not carry it.
  public static let solidOpacityRange: ClosedRange<Double> = 0.6...1
  public static let cornerRange: ClosedRange<Double> = 8...40

  public var material = Material.solid
  /// `#RRGGBB`, dark enough for white text; nil is black.
  public var tint: String?
  /// How much the colour covers: all of it for the black island, a veil on glass.
  public var opacity = 1.0
  public var corners = 30.0
  public var border = false

  public init(
    material: Material = .solid, tint: String? = nil, opacity: Double = 1, corners: Double = 30, border: Bool = false
  ) {
    self.material = material
    self.tint = tint
    self.opacity = opacity
    self.corners = corners
    self.border = border
  }

  /// Keys missing in older saves, and values from newer versions, read as the default.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let defaults = IslandLook()
    material = (try? container.decodeIfPresent(Material.self, forKey: .material)) ?? defaults.material
    tint = (try? container.decodeIfPresent(String.self, forKey: .tint)).flatMap(HexColor.normalized)
    opacity = (try? container.decodeIfPresent(Double.self, forKey: .opacity)) ?? defaults.opacity
    corners = (try? container.decodeIfPresent(Double.self, forKey: .corners)) ?? defaults.corners
    border = (try? container.decodeIfPresent(Bool.self, forKey: .border)) ?? defaults.border
    self = clamped
  }

  public var clamped: IslandLook {
    var copy = self
    let range = material == .solid ? Self.solidOpacityRange : Self.opacityRange
    copy.opacity = min(max(opacity, range.lowerBound), range.upperBound)
    copy.corners = min(max(corners, Self.cornerRange.lowerBound), Self.cornerRange.upperBound)
    copy.tint = tint.flatMap(HexColor.underWhiteText)
    return copy
  }

  func with(corners: Double) -> IslandLook {
    var copy = self
    copy.corners = corners
    return copy.clamped
  }

  public struct Preset: Identifiable, Sendable {
    public let name: String
    public let look: IslandLook
    public var id: String { name }
  }

  /// The colours offered, all dark enough for the widgets' white text.
  public static let swatches = [
    "#2B2B2E", "#101B33", "#0B4EA2", "#4B2E83", "#8A1F4D", "#8C2F1B", "#7A5200", "#1F5F3A", "#0F5C66",
  ]

  /// What the islands start with.
  public static let standard = IslandLook(material: .glass, opacity: 0.35)

  /// Three that stay the same over anything, three of glass.
  public static let presets = [
    Preset(name: "Black", look: IslandLook()),
    Preset(name: "Graphite", look: IslandLook(tint: "#2B2B2E", border: true)),
    Preset(name: "Midnight", look: IslandLook(tint: "#101B33", border: true)),
    Preset(name: "Glass", look: standard),
    Preset(name: "Clear", look: IslandLook(material: .clear, opacity: 0.15)),
    Preset(name: "Ocean", look: IslandLook(material: .glass, tint: "#0B4EA2", opacity: 0.45)),
  ]
}

/// The islands' look in use, for the whole app.
@MainActor
@Observable
public final class SharedIslandLook: SharedSetting {
  public var look: IslandLook {
    didSet { if look != oldValue { storage.set(look, forKey: Self.key) } }
  }
  @ObservationIgnored private let storage: SharedStorage
  private static let key = "islandLook"

  public init(storage: SharedStorage) {
    self.storage = storage
    look = storage.value(forKey: Self.key) ?? .standard
  }
}

/// An island's body: its shape filled as the look says. With Reduce Transparency or
/// Increase Contrast glass gives way to the plain colour, with a border for the latter.
public struct IslandSurface<Outline: Shape>: View {
  private let shape: Outline
  private let look: IslandLook
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast

  /// Light caught by the glass's edge, from above.
  private static var rim: LinearGradient {
    LinearGradient(
      colors: [.white.opacity(0.55), .white.opacity(0.12), .white.opacity(0.28)], startPoint: .topLeading,
      endPoint: .bottomTrailing)
  }

  public init(_ shape: Outline, look: IslandLook) {
    self.shape = shape
    self.look = look
  }

  public var body: some View {
    let color = look.tint.flatMap(HexColor.color)
    let isPlain = reduceTransparency || contrast == .increased
    Group {
      if isPlain || look.material == .solid {
        shape.fill((color ?? .black).opacity(isPlain ? 1 : look.opacity))
      } else {
        // The colour under the glass, as Apple asks for the clear kind: text stays
        // readable and the glass keeps its bright edge. The glass's own tint turns grey
        // in a window that is never key.
        Color.clear
          .glassEffect(look.material == .clear ? .clear : .regular, in: shape)
          .background { shape.fill((color ?? .black).opacity(look.opacity)) }
          // A gradient through a mask: stroked with it, the line was painted again by the
          // processor, as large as the island, at every frame of an opening.
          .overlay { Self.rim.mask { shape.stroke(lineWidth: 1) } }
      }
    }
    .overlay {
      if look.border || contrast == .increased {
        shape.stroke(.white.opacity(contrast == .increased ? 0.5 : 0.16), lineWidth: 1)
      }
    }
  }
}

/// The rows for an islands' look, in Settings → Edge Islands and Notch Island.
public struct IslandLookRows: View {
  @Binding private var look: IslandLook
  private let presetCorners: Double

  /// `presetCorners`: the corners that come with the presets.
  public init(look: Binding<IslandLook>, presetCorners: Double = IslandLook().corners) {
    _look = Binding(get: { look.wrappedValue }, set: { look.wrappedValue = $0.clamped })
    self.presetCorners = presetCorners
  }

  public var body: some View {
    HStack(spacing: 10) {
      ForEach(IslandLook.presets) { preset in tile(preset) }
    }
    .frame(maxWidth: .infinity)
    Picker("Material", selection: $look.material) {
      Text("Solid").tag(IslandLook.Material.solid)
      Text("Glass").tag(IslandLook.Material.glass)
      Text("Clear Glass").tag(IslandLook.Material.clear)
    }
    .pickerStyle(.segmented)
    TintRow("Color", none: "Black", swatches: IslandLook.swatches, hex: $look.tint)
    slider(
      "Opacity", value: $look.opacity,
      range: look.material == .solid ? IslandLook.solidOpacityRange : IslandLook.opacityRange, step: 0.05
    ) { "\(Int(($0 * 100).rounded()))%" }
    slider("Corners", value: $look.corners, range: IslandLook.cornerRange, step: 1) { "\(Int($0)) pt" }
    Toggle("Border", isOn: $look.border)
  }

  /// A preset as a small island over a colourful ground, so glass shows as glass.
  private func tile(_ preset: IslandLook.Preset) -> some View {
    let chosen = preset.look.with(corners: presetCorners)
    let isChosen = look == chosen
    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
    return Button {
      look = chosen
    } label: {
      VStack(spacing: 4) {
        ZStack {
          LinearGradient(
            colors: [.orange, .pink, .purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)
          IslandSurface(RoundedRectangle(cornerRadius: 7, style: .continuous), look: preset.look)
            .padding(.vertical, 7)
            .padding(.horizontal, 10)
        }
        .frame(height: 44)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.accentColor, lineWidth: isChosen ? 2 : 0))
        Text(LocalizedStringKey(preset.name)).font(.caption).foregroundStyle(isChosen ? .primary : .secondary)
      }
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }

  private func slider(
    _ title: LocalizedStringKey, value: Binding<Double>, range: ClosedRange<Double>, step: Double,
    label: (Double) -> String
  ) -> some View {
    LabeledContent(title) {
      HStack(spacing: TsukumoTokens.Spacing.sm) {
        Slider(value: value, in: range, step: step).frame(minWidth: 160)
        Text(verbatim: label(value.wrappedValue)).monospacedDigit().frame(minWidth: 64, alignment: .trailing)
      }
    }
  }
}
