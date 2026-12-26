// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import MadeWidgets
import ModuleKit
import SwiftUI

/// Collects what does not fit while a widget is drawn for its check.
@MainActor
final class MadeProbe {
  private(set) var problems: [String] = []
  func report(_ problem: String) { if !problems.contains(problem) { problems.append(problem) } }
}

extension EnvironmentValues {
  @Entry var madeProbe: MadeProbe?
}

/// A piece of a widget made by Claude, drawn with Tsukumo's own views.
struct MadeNodeView: View {
  let node: MadeNode
  let tint: Color
  let press: (String) -> Void
  @Environment(\.widgetAccent) private var accent

  var body: some View {
    switch node {
    case .row(let nodes, let gap, let align):
      HStack(alignment: align == "start" ? .top : align == "end" ? .bottom : .center, spacing: gap) { each(nodes) }
    case .column(let nodes, let gap, let align):
      VStack(alignment: align == "start" ? .leading : align == "end" ? .trailing : .center, spacing: gap) {
        each(nodes)
      }
    case .text(let text, let style, let color, let lines):
      MadeText(text: text, font: Self.font(style), lines: lines).foregroundStyle(fill(color))
    case .symbol(let name, let style, let color):
      Image(systemName: name).font(Self.font(style)).foregroundStyle(fill(color)).accessibilityHidden(true)
    case .gauge(let value, let label, let color): gauge(value, label, fill(color))
    case .bar(let value, let color):
      Capsule().fill(.white.opacity(0.14)).frame(height: 6)
        .overlay(alignment: .leading) {
          GeometryReader { space in
            Capsule().fill(fill(color)).frame(width: value > 0 ? max(6, space.size.width * value) : 0)
          }
        }
        .accessibilityElement().accessibilityValue(Text(value.formatted(.percent.precision(.fractionLength(0)))))
    case .chart(let points, let isLine, let color): MadeChart(points: points, isLine: isLine, color: fill(color))
    case .shape(let shape, let size, let color): shapeView(shape, size, fill(color))
    case .spacer: Spacer(minLength: 0)
    case .divider: Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
    case .button, .toggle, .link: control
    }
  }

  private func each(_ nodes: [MadeNode]) -> some View {
    ForEach(Array(nodes.enumerated()), id: \.offset) { MadeNodeView(node: $0.element, tint: tint, press: press) }
  }

  @ViewBuilder private var control: some View {
    switch node {
    case .button(let title, let symbol, let action, let color):
      Button {
        press(action)
      } label: {
        HStack(spacing: 4) {
          if let symbol { Image(systemName: symbol) }
          if !title.isEmpty { MadeText(text: title, font: .system(size: 10, weight: .semibold), lines: 1) }
        }
        .font(.system(size: 10, weight: .semibold))
        .padding(.horizontal, title.isEmpty ? 0 : 8)
        .frame(minWidth: 20)
        .frame(height: 20)
        .background(fill(color).opacity(0.4), in: Capsule())
        .contentShape(Capsule())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(verbatim: title.isEmpty ? action : title))
    case .toggle(let isOn, let label, let action, let color):
      Button {
        press(action)
      } label: {
        HStack(spacing: 5) {
          Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.system(size: 13))
            .foregroundStyle(isOn ? AnyShapeStyle(fill(color)) : AnyShapeStyle(.secondary))
          if !label.isEmpty { MadeText(text: label, font: .system(size: 11), lines: 1) }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityAddTraits(isOn ? .isSelected : [])
    case .link(let title, let url):
      Button {
        NSWorkspace.shared.open(url)
      } label: {
        MadeText(text: title, font: .system(size: 11, weight: .medium), lines: 1).foregroundStyle(fill(.tint))
      }
      .buttonStyle(.plain)
      .help(Text(verbatim: url.absoluteString))
    default: EmptyView()
    }
  }

  private func gauge(_ value: Double, _ label: String, _ color: Color) -> some View {
    ZStack {
      Circle().stroke(.white.opacity(0.14), lineWidth: 4)
      Circle().trim(from: 0, to: value).stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
        .rotationEffect(.degrees(-90))
      if !label.isEmpty {
        MadeText(text: label, font: .system(size: 9, weight: .bold), lines: 1).padding(.horizontal, 4)
      }
    }
    .padding(2)
    .frame(width: 36, height: 36)
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private func shapeView(_ shape: String, _ size: Double, _ color: Color) -> some View {
    switch shape {
    case "circle": Circle().fill(color).frame(width: size, height: size)
    case "capsule": Capsule().fill(color).frame(width: size * 2, height: size)
    default: RoundedRectangle(cornerRadius: size / 5, style: .continuous).fill(color).frame(width: size, height: size)
    }
  }

  private func fill(_ color: MadeColor) -> Color {
    switch color {
    case .primary: .primary
    case .secondary: .secondary
    case .tint: accent ?? tint
    default: HexColor.color(color.name) ?? .primary
    }
  }

  private static func font(_ style: MadeStyle) -> Font {
    switch style {
    case .body: .system(size: 12, weight: .medium)
    case .title: .system(size: 15, weight: .semibold)
    case .big: .system(size: 30, weight: .semibold, design: .rounded)
    case .caption: .system(size: 10)
    }
  }
}

/// Text that says to the probe, when there is one, that it was cut.
private struct MadeText: View {
  let text: String
  let font: Font
  let lines: Int
  @Environment(\.madeProbe) private var probe

  var body: some View {
    let shown = Text(verbatim: text).font(font).lineLimit(lines)
    if let probe {
      FitProbe(name: "the text \"\(text.prefix(40))\"", probe: probe) {
        shown
        Text(verbatim: text).font(font).fixedSize(horizontal: false, vertical: true).hidden()
      }
    } else {
      shown
    }
  }
}

/// Lays out its first view and reports when the space it got is smaller than the last
/// one, the same content without limits, needs.
struct FitProbe: Layout {
  let name: String
  let probe: MadeProbe
  /// Measured against the space offered: a stack that is too tall takes more than that.
  var isWhole = false

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    subviews.first?.sizeThatFits(proposal) ?? .zero
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let space = ProposedViewSize(bounds.size)
    if let whole = subviews.last?.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)) {
      let offered = isWhole ? proposal.replacingUnspecifiedDimensions(by: bounds.size) : bounds.size
      let tall = whole.height - min(bounds.height, offered.height)
      let wide = whole.width - min(bounds.width, offered.width)
      let problem =
        tall > 1
        ? "\(name) does not fit: it needs \(Int(tall.rounded(.up))) points more in height, or in width"
        : wide > 1 ? "\(name) does not fit: it needs \(Int(wide.rounded(.up))) points more in width" : nil
      // SwiftUI lays out on the main thread when drawing a picture.
      if let problem { MainActor.assumeIsolated { probe.report(problem) } }
    }
    for view in subviews { view.place(at: bounds.origin, anchor: .topLeading, proposal: space) }
  }

  // Without an answer here SwiftUI places the views in every size it only tries, zero
  // included, to find their guides: whole texts were reported as cut.
  func explicitAlignment(
    of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) -> CGFloat? { nil }

  func explicitAlignment(
    of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) -> CGFloat? { nil }
}

/// Bars from zero, or a line between the lowest and the highest point.
private struct MadeChart: View {
  let points: [Double]
  let isLine: Bool
  let color: Color

  var body: some View {
    Canvas { context, size in
      let low = isLine ? points.min() ?? 0 : min(0, points.min() ?? 0)
      let range = max((points.max() ?? 0) - low, .ulpOfOne)
      let step = size.width / Double(isLine ? max(points.count - 1, 1) : points.count)
      let height = { (value: Double) in (value - low) / range * (size.height - 3) + 1.5 }
      if isLine {
        var line = Path()
        for (index, point) in points.enumerated() {
          let place = CGPoint(x: Double(index) * step, y: size.height - height(point))
          if index == 0 { line.move(to: place) } else { line.addLine(to: place) }
        }
        context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
      } else {
        let gap = min(3, step * 0.3)
        for (index, point) in points.enumerated() {
          let bar = CGRect(
            x: Double(index) * step + gap / 2, y: size.height - height(point), width: step - gap, height: height(point))
          context.fill(Path(roundedRect: bar, cornerRadius: min(2.5, bar.width / 2)), with: .color(color))
        }
      }
    }
    .frame(minWidth: 30, idealWidth: 60, maxWidth: .infinity, minHeight: 16, idealHeight: 26, maxHeight: .infinity)
    .accessibilityHidden(true)
  }
}

/// The whole widget: Tsukumo's tile around the pieces.
struct MadeTile: View {
  let widget: MadeWidget
  let node: MadeNode?
  /// In place of the pieces: opens the settings where its data can be allowed.
  var allow: (() -> Void)?
  var press: (String) -> Void = { _ in }
  @Environment(\.madeProbe) private var probe

  private var tint: Color { HexColor.color(widget.tint) ?? .blue }

  var body: some View {
    WidgetTile(symbol: widget.symbol, title: Text(verbatim: widget.name), tint: tint) {
      if let allow {
        Button(action: allow) {
          Text("Allow its data…").font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text("Not allowed to read its data. Allow it in Settings, Edge Islands."))
      } else if let node {
        let pieces = MadeNodeView(node: node, tint: tint, press: press)
        if let probe {
          // The overlay is offered exactly the tile's room.
          Color.clear.overlay(alignment: .bottomLeading) {
            FitProbe(name: "the content", probe: probe, isWhole: true) {
              pieces
              pieces.environment(\.madeProbe, nil).hidden()
            }
          }
        } else {
          pieces
        }
      }
    }
  }
}

extension WidgetSize {
  /// From "2x1".
  init?(made: String) {
    let parts = made.split(separator: "x").compactMap { Int($0) }
    guard parts.count == 2 else { return nil }
    self.init(columns: parts[0], rows: parts[1])
  }
}
