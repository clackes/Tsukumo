// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI

/// DockFix's floating player as chosen: its shape (a pill by default) and whether it is
/// open; open, it comes back at the next launch. Where it was left is kept apart
/// (`DockModule.floatingOriginKey`), so moving it does not touch the dock.
struct DockFloatingPlayerSettings: Codable, Equatable, Sendable {
  var layout = NowPlayingFloatingLayout.pill
  var isOpen = false

  init() {}

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    layout = (try? container.decodeIfPresent(NowPlayingFloatingLayout.self, forKey: .layout)) ?? .pill
    isOpen = (try? container.decodeIfPresent(Bool.self, forKey: .isOpen)) ?? false
  }
}

/// Where the floating player goes. Pure, so it is tested.
enum DockFloatingPlacement {
  /// Space kept from the screen's edges.
  static let margin: CGFloat = 20

  /// Where it was left, moved inside the visible part of the screen it is mostly on;
  /// when it was never moved, or is on no screen any more, the top right corner of
  /// `fallback`.
  static func frame(size: CGSize, saved: CGPoint?, screens: [CGRect], fallback: CGRect) -> CGRect {
    if let saved {
      let rect = CGRect(origin: saved, size: size)
      let overlaps = screens.map { ($0, $0.intersection(rect)) }.filter { !$0.1.isNull && !$0.1.isEmpty }
      if let screen = overlaps.max(by: { $0.1.width * $0.1.height < $1.1.width * $1.1.height })?.0 {
        return CGRect(origin: inside(saved, size: size, visible: screen), size: size)
      }
    }
    let corner = CGPoint(x: fallback.maxX - size.width - margin, y: fallback.maxY - size.height - margin)
    return CGRect(origin: inside(corner, size: size, visible: fallback), size: size)
  }

  private static func inside(_ origin: CGPoint, size: CGSize, visible: CGRect) -> CGPoint {
    CGPoint(
      x: min(max(origin.x, visible.minX), max(visible.minX, visible.maxX - size.width)),
      y: min(max(origin.y, visible.minY), max(visible.minY, visible.maxY - size.height)))
  }
}

/// The floating player's window: over every app and on every Space, moved by dragging
/// its background, never taking the focus from the app in front.
@MainActor
final class DockFloatingPlayer {
  /// Its new place once moved by the user, and its close button.
  var onMove: ((CGPoint) -> Void)?
  var onClose: (() -> Void)?
  private var panel: NSPanel?
  private var moveObserver: NSObjectProtocol?
  private var shown: (layout: NowPlayingFloatingLayout, musicApp: MusicApp)?

  var isShown: Bool { panel != nil }

  /// Shows it, at `saved` when it opens; open already in the same shape, it stays as it is.
  func show(layout: NowPlayingFloatingLayout, musicApp: MusicApp, saved: CGPoint?) {
    if let shown, shown.layout == layout, shown.musicApp == musicApp, panel != nil { return }
    let origin = panel?.frame.origin ?? saved
    let frame = DockFloatingPlacement.frame(
      size: layout.size, saved: origin, screens: NSScreen.screens.map(\.visibleFrame),
      fallback: NSScreen.main?.visibleFrame ?? CGRect(origin: .zero, size: CGSize(width: 1440, height: 900)))
    let root = NowPlayingFloatingPlayer(layout: layout) { [weak self] in self?.onClose?() }
      .environment(\.preferredMusicApp, musicApp)
    let panel = panel ?? makePanel(frame: frame)
    panel.contentView = NSHostingView(rootView: root)
    panel.setFrame(frame, display: true)
    panel.orderFrontRegardless()
    self.panel = panel
    shown = (layout, musicApp)
  }

  func close() {
    if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
    moveObserver = nil
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
    shown = nil
  }

  private func makePanel(frame: CGRect) -> NSPanel {
    let panel = NSPanel(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isFloatingPanel = true
    panel.level = .floating
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = true
    panel.isMovableByWindowBackground = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    moveObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.didMoveNotification, object: panel, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, let origin = self.panel?.frame.origin else { return }
        self.onMove?(origin)
      }
    }
    return panel
  }
}
