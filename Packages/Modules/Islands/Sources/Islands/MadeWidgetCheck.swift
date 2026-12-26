// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import MadeWidgets
import ModuleKit
import SwiftUI

/// The check a widget passes before the user sees it (DESIGN.md §2.1.14): the script runs
/// with and without data, its buttons work, and in every size nothing is cut or too dark.
@MainActor
enum MadeWidgetCheck {
  struct Outcome {
    let problems: [String]
    let picture: Data?
    /// What was drawn, for the preview: the sample data in the default size.
    let sample: MadeNode?
  }

  static func run(_ widget: MadeWidget, runner: any MadeScriptRunner) async -> Outcome {
    let script = MadeScript(widget: widget, runner: runner)
    var problems: [String] = []
    if !isSymbol(widget.symbol) { problems.append("\"\(widget.symbol)\" is not an SF Symbol.") }
    if !HexColor.isReadableOnDark(widget.tint) {
      problems.append("tint \(widget.tint) is too dark to read: use a lighter color.")
    }
    if !widget.hosts.isEmpty { await problems.append(contentsOf: checkRequests(script)) }

    var drawn: [(WidgetSize, MadeNode)] = []
    for size in widget.sizes.compactMap(WidgetSize.init(made:)) {
      do {
        let node = try await script.draw(size, state: [:], isPreview: true)
        drawn.append((size, node))
        problems.append(contentsOf: look(widget, node, size).map { "In \(size.columns)x\(size.rows), \($0)." })
        if !widget.hosts.isEmpty {
          let before = try await script.draw(size, state: [:])
          problems.append(
            contentsOf: look(widget, before, size).map {
              "In \(size.columns)x\(size.rows), before data arrives, \($0)."
            })
        }
      } catch {
        problems.append("In \(size.columns)x\(size.rows): \(error.localizedDescription)")
        // The other sizes would say the same.
        break
      }
    }
    await problems.append(contentsOf: checkPresses(script, drawn))
    let unique = problems.reduce(into: [String]()) { list, item in if !list.contains(item) { list.append(item) } }
    return Outcome(problems: Array(unique.prefix(12)), picture: picture(widget, drawn), sample: drawn.first?.1)
  }

  private static func checkRequests(_ script: MadeScript) async -> [String] {
    do {
      return try await script.requests(state: [:]).isEmpty
        ? ["\"hosts\" names a host but requests() asks for nothing."] : []
    } catch {
      return [error.localizedDescription]
    }
  }

  /// Each button once, from the first state, and the drawing after it.
  private static func checkPresses(_ script: MadeScript, _ drawn: [(WidgetSize, MadeNode)]) async -> [String] {
    var problems: [String] = []
    var tried: Set<String> = []
    for (size, node) in drawn {
      for action in node.presses where tried.count < 12 && tried.insert(action).inserted {
        do {
          let answer = try await script.press(action, state: [:], isPreview: true)
          let after = try await script.draw(size, state: answer.state, isPreview: true)
          let cut = look(script.widget, after, size)
          problems.append(contentsOf: cut.map { "In \(size.columns)x\(size.rows), after \"\(action)\", \($0)." })
        } catch {
          problems.append("The button \"\(action)\": \(error.localizedDescription)")
        }
      }
    }
    return problems
  }

  /// What is wrong with a drawing in a size.
  static func look(_ widget: MadeWidget, _ node: MadeNode, _ size: WidgetSize) -> [String] {
    let probe = MadeProbe()
    for piece in node.all {
      switch piece {
      case .symbol(let name, _, let color):
        if !isSymbol(name) { probe.report("\"\(name)\" is not an SF Symbol") }
        report(color, probe)
      case .button(_, let symbol?, _, _) where !isSymbol(symbol): probe.report("\"\(symbol)\" is not an SF Symbol")
      case .text(_, _, let color, _): report(color, probe)
      default: break
      }
    }
    _ = render(MadeTile(widget: widget, node: node).environment(\.madeProbe, probe), size)
    return probe.problems
  }

  private static func report(_ color: MadeColor, _ probe: MadeProbe) {
    guard color.name.hasPrefix("#"), !HexColor.isReadableOnDark(color.name) else { return }
    probe.report("the color \(color.name) is too dark to read: use a lighter one")
  }

  private static func isSymbol(_ name: String) -> Bool {
    NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
  }

  private static func render(_ view: some View, _ size: WidgetSize) -> CGImage? {
    let frame = WidgetMetrics.frame(size)
    return ImageRenderer(
      content: view.frame(width: frame.width, height: frame.height).environment(\.colorScheme, .dark)
    )
    .cgImage
  }

  /// Every size side by side on dark, for Claude to look at.
  private static func picture(_ widget: MadeWidget, _ drawn: [(WidgetSize, MadeNode)]) -> Data? {
    guard !drawn.isEmpty else { return nil }
    let sheet = HStack(alignment: .top, spacing: 16) {
      ForEach(drawn, id: \.0) { size, node in
        let frame = WidgetMetrics.frame(size)
        MadeTile(widget: widget, node: node).frame(width: frame.width, height: frame.height)
      }
    }
    .padding(16)
    .background(Color(white: 0.14))
    .environment(\.colorScheme, .dark)
    let renderer = ImageRenderer(content: sheet)
    renderer.scale = 2
    return renderer.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
  }
}
