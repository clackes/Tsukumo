// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// One line of text that, when it does not fit, waits, slides to show its end, waits
/// and comes back, a few times (NotchNook's long text in its live activities). Still
/// when it fits and with Reduce Motion, where it ends in "…" as before. It asks for no
/// more width than the text needs, so a spacer beside it still gets the rest.
public struct MarqueeText: View {
  private let text: String
  private let font: Font
  @State private var textWidth: CGFloat = 0
  @State private var boxWidth: CGFloat = 0
  @State private var offset: CGFloat = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// Before each slide and at the end of it.
  static let pause = Duration.seconds(1.5)
  /// Points a second.
  static let speed: CGFloat = 30
  /// Slides, then it stays at the start.
  static let rounds = 3

  public init(_ text: String, font: Font) {
    self.text = text
    self.font = font
  }

  public var body: some View {
    let overflow = Self.overflow(text: textWidth, box: boxWidth)
    Group {
      if reduceMotion || overflow <= 0 {
        Text(verbatim: text).font(font).lineLimit(1).truncationMode(.tail)
      } else {
        Text(verbatim: text).font(font).lineLimit(1).fixedSize().offset(x: offset)
      }
    }
    .frame(maxWidth: textWidth > 0 ? textWidth : nil, alignment: .leading)
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      boxWidth = $0
    }
    .clipped()
    .background {
      // The text's own width, measured off screen.
      Text(verbatim: text).font(font).lineLimit(1).fixedSize().hidden()
        .onGeometryChange(for: CGFloat.self) {
          $0.size.width
        } action: {
          textWidth = $0
        }
    }
    .task(id: Self.Run(text: text, overflow: overflow, still: reduceMotion)) { await slide(overflow) }
    .accessibilityElement()
    .accessibilityLabel(Text(verbatim: text))
  }

  /// How far the text has to slide to show its end.
  static func overflow(text: CGFloat, box: CGFloat) -> CGFloat {
    guard text > 0, box > 0 else { return 0 }
    let over = text - box
    return over > 1 ? over.rounded(.up) : 0
  }

  static func slideDuration(_ overflow: CGFloat) -> Double { Double(overflow / speed) }

  private struct Run: Equatable {
    let text: String
    let overflow: CGFloat
    let still: Bool
  }

  private func slide(_ overflow: CGFloat) async {
    offset = 0
    guard overflow > 0, !reduceMotion else { return }
    let duration = Self.slideDuration(overflow)
    for _ in 0..<Self.rounds {
      try? await Task.sleep(for: Self.pause)
      guard !Task.isCancelled else { return }
      withAnimation(.linear(duration: duration)) { offset = -overflow }
      try? await Task.sleep(for: .seconds(duration) + Self.pause)
      guard !Task.isCancelled else { return }
      withAnimation(.easeInOut(duration: 0.35)) { offset = 0 }
      try? await Task.sleep(for: .milliseconds(350))
    }
  }
}
