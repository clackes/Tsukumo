// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

extension EnvironmentValues {
  /// Now Playing in a dock row shows sound levels in place of the progress, as the
  /// maintainer's DockFix ("levels" on, "progress" off).
  @Entry public var nowPlayingShowsLevels = false
  /// Now Playing on the widgets' own background in place of its cover's colours, as
  /// DockFix's "Glass" style (its "Album Colors" is the default).
  @Entry public var nowPlayingGlass = false
  /// The app Now Playing opens while nothing plays (DockFix's "preferred music app").
  @Entry public var preferredMusicApp = MusicApp.automatic
  /// DockFix's "scroll": a title or an artist too long for the Dock's tile slides to
  /// show its end (`MarqueeText`) instead of ending in "…".
  @Entry public var nowPlayingScrollsTitles = false
  /// DockFix's "progress": the progress line under the titles; off, nothing there
  /// (unless the sound levels are chosen).
  @Entry public var nowPlayingShowsProgress = true
}

/// Four bars that rise and fall while a track plays, as DockFix's Now Playing
/// "levels"; low and still while it is paused, or with Reduce Motion. They follow no
/// real sound (that would need the audio itself): each bar is one repeating
/// `CABasicAnimation`, computed by the render server like `LiveProgressBar`, so the
/// app does no work per frame.
public struct LiveLevelBars: NSViewRepresentable {
  private let isPlaying: Bool

  public init(isPlaying: Bool) {
    self.isPlaying = isPlaying
  }

  public func makeNSView(context: Context) -> LiveLevelsView { LiveLevelsView() }

  public func updateNSView(_ view: LiveLevelsView, context: Context) {
    view.isPlaying = isPlaying
  }
}

@MainActor
public final class LiveLevelsView: NSView {
  public static let animationKey = "tsukumo.levels"
  /// Each bar's time to rise, a little different so they never move together.
  public static let durations: [CFTimeInterval] = [0.42, 0.55, 0.37, 0.49]
  /// How tall a still bar is, against the full height.
  public static let rest: CGFloat = 0.3

  public var isPlaying = false {
    didSet { if isPlaying != oldValue { restart() } }
  }

  public private(set) var bars: [CALayer] = []
  private var laidOutSize = CGSize.zero

  public init() {
    super.init(frame: .zero)
    layer = CALayer()
    wantsLayer = true
    bars = Self.durations.map { _ in
      let bar = CALayer()
      bar.backgroundColor = NSColor.white.cgColor
      bar.anchorPoint = CGPoint(x: 0.5, y: 0)
      layer?.addSublayer(bar)
      return bar
    }
    setAccessibilityElement(false)
  }

  @available(*, unavailable)
  public required init?(coder: NSCoder) { fatalError("init(coder:) unused") }

  override public func layout() {
    super.layout()
    guard bounds.size != laidOutSize else { return }
    laidOutSize = bounds.size
    restart()
  }

  private func restart() {
    let size = bounds.size
    let count = CGFloat(bars.count)
    let width = max(1, (size.width - (count - 1) * 2) / count)
    let moves = isPlaying && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    for (index, bar) in bars.enumerated() {
      bar.bounds = CGRect(x: 0, y: 0, width: width, height: size.height)
      bar.position = CGPoint(x: CGFloat(index) * (width + 2) + width / 2, y: 0)
      bar.cornerRadius = min(width / 2, 1.5)
      bar.removeAnimation(forKey: Self.animationKey)
      bar.transform = CATransform3DMakeScale(1, Self.rest, 1)
      guard moves else { continue }
      let rise = CABasicAnimation(keyPath: "transform.scale.y")
      rise.fromValue = Self.rest
      rise.toValue = 1
      rise.duration = Self.durations[index]
      rise.autoreverses = true
      rise.repeatCount = .infinity
      rise.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      // Started at a different point of its rise each, so they are out of step at once.
      rise.timeOffset = Self.durations[index] * Double(index) / Double(bars.count)
      bar.add(rise, forKey: Self.animationKey)
    }
  }
}
