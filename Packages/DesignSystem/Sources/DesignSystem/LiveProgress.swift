// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

/// Track progress while playing: a capsule that grows until the end.
///
/// Takes the place of `ProgressView(timerInterval:)`, which SwiftUI updates on
/// every frame, redoing the layout of the whole panel (open island and
/// lock screen, Docs/PERF.md). Here there is a single linear `CABasicAnimation`
/// up to the end of the track, computed by the render server.
public struct LiveProgressBar: NSViewRepresentable {
  private let interval: ClosedRange<Date>
  private let trackOpacity: CGFloat

  public init(interval: ClosedRange<Date>, trackOpacity: CGFloat = 0.25) {
    self.interval = interval
    self.trackOpacity = trackOpacity
  }

  public func makeNSView(context: Context) -> LiveProgressView { LiveProgressView() }

  public func updateNSView(_ view: LiveProgressView, context: Context) {
    view.trackOpacity = trackOpacity
    view.interval = interval
  }
}

@MainActor
public final class LiveProgressView: NSView {
  public static let animationKey = "tsukumo.progress"

  public var interval: ClosedRange<Date>? {
    didSet { if interval != oldValue { restart() } }
  }
  public var trackOpacity: CGFloat = 0.25 {
    didSet { track.backgroundColor = NSColor.white.withAlphaComponent(trackOpacity).cgColor }
  }

  public let track = CALayer()
  public let fill = CALayer()
  private var laidOutSize = CGSize.zero

  public init() {
    super.init(frame: .zero)
    layer = CALayer()
    wantsLayer = true
    track.backgroundColor = NSColor.white.withAlphaComponent(trackOpacity).cgColor
    track.masksToBounds = true
    fill.backgroundColor = NSColor.white.cgColor
    fill.anchorPoint = CGPoint(x: 0, y: 0.5)
    track.addSublayer(fill)
    layer?.addSublayer(track)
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

  /// Fraction elapsed at instant `now`, between 0 and 1.
  public nonisolated static func fraction(of interval: ClosedRange<Date>, at now: Date) -> Double {
    let total = interval.upperBound.timeIntervalSince(interval.lowerBound)
    guard total > 0 else { return 1 }
    return min(max(now.timeIntervalSince(interval.lowerBound) / total, 0), 1)
  }

  private func restart() {
    let size = bounds.size
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    track.frame = CGRect(origin: .zero, size: size)
    track.cornerRadius = size.height / 2
    fill.cornerRadius = size.height / 2
    fill.removeAnimation(forKey: Self.animationKey)
    guard let interval, size.width > 0 else {
      fill.bounds = CGRect(x: 0, y: 0, width: 0, height: size.height)
      return
    }
    let now = Date()
    let start = size.width * Self.fraction(of: interval, at: now)
    fill.position = CGPoint(x: 0, y: size.height / 2)
    fill.bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height)
    let remaining = interval.upperBound.timeIntervalSince(now)
    guard remaining > 0 else { return }
    let grow = CABasicAnimation(keyPath: "bounds.size.width")
    grow.fromValue = start
    grow.toValue = size.width
    grow.duration = remaining
    // Counted from `now`, not from when the transaction reaches the render server: with a
    // busy main thread the bar would stay behind the track by that delay until it ends.
    grow.beginTime = fill.convertTime(CACurrentMediaTime(), from: nil)
    grow.fillMode = .backwards
    grow.timingFunction = CAMediaTimingFunction(name: .linear)
    grow.isRemovedOnCompletion = false
    fill.add(grow, forKey: Self.animationKey)
  }
}

/// Progress traced around a rounded square, as DockFix's 1-wide Now Playing draws it
/// around the cover. Like `LiveProgressBar`, it moves in the render server: one
/// animation per track or seek, nothing on the main thread meanwhile. Without an
/// interval (paused) it stands at `fraction`.
public struct LiveProgressRing: NSViewRepresentable {
  private let interval: ClosedRange<Date>?
  private let fraction: Double
  private let cornerRadius: CGFloat
  private let lineWidth: CGFloat

  public init(interval: ClosedRange<Date>?, fraction: Double, cornerRadius: CGFloat, lineWidth: CGFloat = 3) {
    self.interval = interval
    self.fraction = fraction
    self.cornerRadius = cornerRadius
    self.lineWidth = lineWidth
  }

  public func makeNSView(context: Context) -> LiveProgressRingView { LiveProgressRingView() }

  public func updateNSView(_ view: LiveProgressRingView, context: Context) {
    view.update(interval: interval, fraction: fraction, cornerRadius: cornerRadius, lineWidth: lineWidth)
  }
}

@MainActor
public final class LiveProgressRingView: NSView {
  public let track = CAShapeLayer()
  public let fill = CAShapeLayer()
  private var interval: ClosedRange<Date>?
  private var fraction = 0.0
  private var cornerRadius: CGFloat = 8
  private var lineWidth: CGFloat = 3
  private var laidOutSize = CGSize.zero

  public init() {
    super.init(frame: .zero)
    layer = CALayer()
    wantsLayer = true
    for shape in [track, fill] {
      shape.fillColor = nil
      shape.lineCap = .round
      layer?.addSublayer(shape)
    }
    track.strokeColor = NSColor.white.withAlphaComponent(0.22).cgColor
    fill.strokeColor = NSColor.white.cgColor
    setAccessibilityElement(false)
  }

  @available(*, unavailable)
  public required init?(coder: NSCoder) { fatalError("init(coder:) unused") }

  func update(interval: ClosedRange<Date>?, fraction: Double, cornerRadius: CGFloat, lineWidth: CGFloat) {
    guard
      interval != self.interval || fraction != self.fraction || cornerRadius != self.cornerRadius
        || lineWidth != self.lineWidth
    else { return }
    self.interval = interval
    self.fraction = fraction
    self.cornerRadius = cornerRadius
    self.lineWidth = lineWidth
    restart()
  }

  override public func layout() {
    super.layout()
    guard bounds.size != laidOutSize else { return }
    laidOutSize = bounds.size
    restart()
  }

  /// The ring starts at the top centre and runs clockwise, as a clock's hand.
  nonisolated static func path(in rect: CGRect, cornerRadius: CGFloat) -> CGPath {
    let radius = min(cornerRadius, rect.width / 2, rect.height / 2)
    let path = CGMutablePath()
    path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
    path.addArc(
      tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: radius
    )
    path.addArc(
      tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: radius
    )
    path.addArc(
      tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: radius
    )
    path.addArc(
      tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.midX, y: rect.maxY), radius: radius
    )
    path.closeSubpath()
    return path
  }

  private func restart() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    let rect = bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
    let path = Self.path(in: rect, cornerRadius: cornerRadius)
    for shape in [track, fill] {
      shape.frame = bounds
      shape.path = path
      shape.lineWidth = lineWidth
    }
    fill.removeAnimation(forKey: LiveProgressView.animationKey)
    guard let interval else {
      fill.strokeEnd = min(max(fraction, 0), 1)
      return
    }
    let now = Date()
    let start = LiveProgressView.fraction(of: interval, at: now)
    fill.strokeEnd = 1
    let remaining = interval.upperBound.timeIntervalSince(now)
    guard remaining > 0 else { return }
    let grow = CABasicAnimation(keyPath: "strokeEnd")
    grow.fromValue = start
    grow.toValue = 1
    grow.duration = remaining
    grow.timingFunction = CAMediaTimingFunction(name: .linear)
    grow.isRemovedOnCompletion = false
    fill.add(grow, forKey: LiveProgressView.animationKey)
  }
}
