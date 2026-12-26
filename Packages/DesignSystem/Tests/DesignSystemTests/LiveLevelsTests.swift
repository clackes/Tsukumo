// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Testing

@testable import DesignSystem

@Suite("Sound levels")
@MainActor
struct LiveLevelsTests {
  @Test("four bars side by side, low and still while paused, rising and falling while playing")
  func bars() throws {
    let view = LiveLevelsView()
    view.frame = CGRect(x: 0, y: 0, width: 20, height: 12)
    view.layout()
    #expect(view.bars.count == 4)
    #expect(view.bars.allSatisfy { $0.animation(forKey: LiveLevelsView.animationKey) == nil })
    #expect(view.bars.allSatisfy { abs($0.transform.m22 - LiveLevelsView.rest) < 0.001 })
    let lefts = view.bars.map { $0.position.x - $0.bounds.width / 2 }
    #expect(lefts == lefts.sorted())
    #expect(abs((view.bars.last?.position.x ?? 0) + (view.bars.last?.bounds.width ?? 0) / 2 - 20) < 0.01)
    view.isPlaying = true
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      let animations = view.bars.compactMap { $0.animation(forKey: LiveLevelsView.animationKey) as? CABasicAnimation }
      #expect(animations.count == 4)
      #expect(Set(animations.map(\.duration)).count == 4)
      #expect(animations.allSatisfy { $0.repeatCount == .infinity && $0.autoreverses })
    }
    view.isPlaying = false
    #expect(view.bars.allSatisfy { $0.animation(forKey: LiveLevelsView.animationKey) == nil })
  }
}
