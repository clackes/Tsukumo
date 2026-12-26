// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Testing

@testable import DesignSystem

@Suite("Progress ring")
@MainActor
struct LiveProgressRingTests {
  @Test("the ring starts at the top centre and stays inside its square")
  func path() {
    let rect = CGRect(x: 0, y: 0, width: 70, height: 70)
    let path = LiveProgressRingView.path(in: rect, cornerRadius: 15)
    #expect(path.currentPoint.x == 35)
    #expect(path.currentPoint.y == 70)
    #expect(rect.insetBy(dx: -0.5, dy: -0.5).contains(path.boundingBox))
  }

  @Test("paused, it stands at the fraction played; playing, it animates to the end")
  func strokeEnd() {
    let view = LiveProgressRingView()
    view.frame = CGRect(x: 0, y: 0, width: 76, height: 76)
    view.layout()
    view.update(interval: nil, fraction: 0.4, cornerRadius: 15, lineWidth: 3)
    #expect(abs(view.fill.strokeEnd - 0.4) < 0.001)
    #expect(view.fill.animation(forKey: LiveProgressView.animationKey) == nil)
    let now = Date()
    view.update(
      interval: now.addingTimeInterval(-30)...now.addingTimeInterval(70), fraction: 0, cornerRadius: 15, lineWidth: 3)
    #expect(view.fill.strokeEnd == 1)
    #expect(view.fill.animation(forKey: LiveProgressView.animationKey) != nil)
  }
}
