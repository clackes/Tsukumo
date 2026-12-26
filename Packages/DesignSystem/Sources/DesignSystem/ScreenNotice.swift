// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import SwiftUI

/// A short notice as a pill at the bottom of the screen with the pointer: it never
/// takes focus or clicks and fades away by itself. Used where the notch is not an
/// option (the Island off) or not the right place (a hint about the key just pressed).
@MainActor
public final class ScreenNotice {
  private let panel: NSPanel
  private var hideTask: Task<Void, Never>?

  public init() {
    panel = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.ignoresMouseEvents = true
    panel.level = .statusBar
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
  }

  public func show(symbol: String, tint: Color, text: Text, for duration: TimeInterval) {
    let host = NSHostingView(rootView: ScreenNoticeView(symbol: symbol, tint: tint, text: text))
    panel.contentView = host
    let size = host.fittingSize
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
    if let frame = screen?.visibleFrame {
      let origin = NSPoint(x: frame.midX - size.width / 2, y: frame.minY + 96)
      panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }
    panel.alphaValue = 1
    panel.orderFrontRegardless()
    hideTask?.cancel()
    hideTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(duration))
      guard !Task.isCancelled, let panel = self?.panel else { return }
      panel.animator().alphaValue = 0
      try? await Task.sleep(for: .milliseconds(300))
      guard !Task.isCancelled else { return }
      panel.orderOut(nil)
    }
  }

  /// A notch notice, shown as a pill.
  public func show(_ alert: NotchAlert, for duration: TimeInterval = 4) {
    show(symbol: alert.symbol, tint: alert.tint.color, text: Text(verbatim: alert.title), for: duration)
  }

  public func close() {
    hideTask?.cancel()
    panel.orderOut(nil)
  }
}

extension NotchAlert.Tint {
  public var color: Color {
    switch self {
    case .orange: .orange
    case .green: .green
    case .blue: .blue
    case .red: .red
    case .purple: .purple
    }
  }
}

extension EventBus {
  /// Beside the notch when the Island listens, otherwise as a pill on screen.
  @MainActor
  public func notify(_ alert: NotchAlert, fallback: ScreenNotice) {
    Task { @MainActor in
      if await subscriberCount(of: .notchAlerts) > 0 {
        await publish(alert, on: .notchAlerts)
      } else {
        fallback.show(alert)
      }
    }
  }
}

private struct ScreenNoticeView: View {
  let symbol: String
  let tint: Color
  let text: Text

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: symbol).foregroundStyle(tint)
      text.font(.system(size: 13, weight: .semibold))
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .background(.regularMaterial, in: Capsule())
    .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
    .padding(8)
    .accessibilityElement(children: .combine)
  }
}
