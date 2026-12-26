// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI

/// A panel that can take the keyboard (Esc closes it) without activating Tsukumo.
final class DockPopoverWindow: NSPanel {
  override var canBecomeKey: Bool { true }
}

/// The window that opens next to a tile: a folder's grid, the month of a clock widget.
/// It closes on the first click outside, on Esc, or when the dock goes; its event
/// monitors exist only while it is open.
@MainActor
final class DockPopover {
  private var panel: DockPopoverWindow?
  private var monitors: [Any] = []
  private var fullScreenObserver: (any NSObjectProtocol)?
  /// What is shown (a folder, a widget tile), to toggle on a second click of its tile.
  private(set) var key: String?
  /// Clicks in this window (the dock's) do not close the grid: the tile toggles it.
  weak var ignoredWindow: NSWindow?

  var isOpen: Bool { panel != nil }

  func show(_ content: some View, key: String, tileRect: CGRect, edge: DockEdge) {
    close()
    let host = NSHostingView(rootView: content)
    let size = host.fittingSize
    let panel = DockPopoverWindow(
      contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.level = .popUpMenu
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
    panel.contentView = host
    panel.setFrame(Self.frame(size: size, tileRect: tileRect, edge: edge), display: true)
    panel.makeKeyAndOrderFront(nil)
    self.panel = panel
    self.key = key
    installMonitors()
  }

  /// DockFix's "centred over a blurred desktop": the content in the middle of the
  /// screen, over what is behind blurred; a click on the blur closes it, as Esc does.
  func showCentered(_ content: some View, key: String, screen: NSScreen) {
    close()
    let host = NSHostingView(rootView: DockCenteredBackdrop(content: AnyView(content)) { [weak self] in self?.close() })
    let panel = DockPopoverWindow(
      contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.level = .popUpMenu
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
    panel.contentView = host
    panel.setFrame(screen.frame, display: true)
    panel.alphaValue = 0
    panel.makeKeyAndOrderFront(nil)
    NSAnimationContext.runAnimationGroup { context in
      context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
      panel.animator().alphaValue = 1
    }
    self.panel = panel
    self.key = key
    installMonitors()
  }

  func close() {
    for monitor in monitors { NSEvent.removeMonitor(monitor) }
    monitors = []
    if let fullScreenObserver { NotificationCenter.default.removeObserver(fullScreenObserver) }
    fullScreenObserver = nil
    panel?.orderOut(nil)
    panel?.close()
    panel = nil
    key = nil
  }

  /// Next to the tile, away from the edge, inside the screen.
  static func frame(size: CGSize, tileRect: CGRect, edge: DockEdge) -> CGRect {
    let gap: CGFloat = 10
    var origin: CGPoint
    switch edge {
    case .bottom: origin = CGPoint(x: tileRect.midX - size.width / 2, y: tileRect.maxY + gap)
    case .left: origin = CGPoint(x: tileRect.maxX + gap, y: tileRect.midY - size.height / 2)
    case .right: origin = CGPoint(x: tileRect.minX - gap - size.width, y: tileRect.midY - size.height / 2)
    }
    if let screen = NSScreen.screens.first(where: { $0.frame.intersects(tileRect) }) ?? NSScreen.screens.first {
      let visible = screen.frame.insetBy(dx: 8, dy: 8)
      origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
      origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)
    }
    return CGRect(origin: origin, size: size)
  }

  private func installMonitors() {
    fullScreenObserver = NotificationCenter.default.addObserver(
      forName: NowPlayingFullScreen.didOpen, object: nil, queue: nil
    ) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
    if let global = NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown],
      handler: { [weak self] event in
        // Global events have no window: the location is in screen coordinates.
        let location = event.locationInWindow
        MainActor.assumeIsolated {
          guard let self else { return }
          // On macOS 26 a click on our own windows reaches global monitors too (see
          // StatusPopover): the dock's tile decides, and the popover takes its own clicks.
          if self.panel?.frame.contains(location) == true || self.ignoredWindow?.frame.contains(location) == true {
            return
          }
          self.close()
        }
      })
    {
      monitors.append(global)
    }
    if let local = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown, .keyDown],
      handler: { [weak self] event in
        let isEscape = event.type == .keyDown && event.keyCode == 53
        if event.type == .keyDown, !isEscape { return event }
        let swallow = MainActor.assumeIsolated { () -> Bool in
          guard let self else { return false }
          let window = event.window
          if isEscape {
            self.close()
            return true
          }
          if window !== self.panel, window !== self.ignoredWindow { self.close() }
          return false
        }
        return swallow ? nil : event
      })
    {
      monitors.append(local)
    }
  }
}

/// The screen behind the centred content, blurred; a click on it closes.
struct DockCenteredBackdrop: View {
  let content: AnyView
  let onClose: () -> Void

  var body: some View {
    ZStack {
      DockBlur()
        .overlay(Color.black.opacity(0.18))
        .contentShape(Rectangle())
        .onTapGesture(perform: onClose)
        .accessibilityLabel(Text("Close"))
        .accessibilityAddTraits(.isButton)
      content
    }
    .ignoresSafeArea()
  }
}

/// What is behind the window, blurred, as Launchpad's folders show the desktop.
struct DockBlur: NSViewRepresentable {
  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.material = .fullScreenUI
    view.blendingMode = .behindWindow
    view.state = .active
    return view
  }

  func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
