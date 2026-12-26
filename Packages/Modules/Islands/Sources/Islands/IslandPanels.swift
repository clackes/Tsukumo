// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import SwiftUI

/// Window that notices the pointer only inside its own frame (no global monitors).
final class HoverView: NSView {
  var onHover: ((Bool) -> Void)?
  private var area: NSTrackingArea?

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let area { removeTrackingArea(area) }
    let area = NSTrackingArea(
      rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
    addTrackingArea(area)
    self.area = area
  }

  /// Called when a drag reaches the view: tracking areas are silent during drags.
  var onDragEnter: (() -> Void)? {
    didSet {
      if onDragEnter == nil { unregisterDraggedTypes() } else { registerForDraggedTypes([.fileURL, .URL]) }
    }
  }

  override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
    onDragEnter?()
    return []
  }

  override func mouseEntered(with event: NSEvent) { onHover?(true) }
  override func mouseExited(with event: NSEvent) { onHover?(false) }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Borderless panels cannot take the keyboard by default: Notes needs it. It stays
/// non-activating, so typing there does not bring Tsukumo to the front.
final class KeyablePanel: NSPanel {
  /// Off for a window with nothing to type in: as the island in use closes, AppKit hands
  /// the keyboard to the next window that takes it, before the app the user was in.
  var takesKeyboard = true

  override var canBecomeKey: Bool { takesKeyboard }
}

final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
  /// Right-click menu. SwiftUI's `.contextMenu` does not open in these panels.
  var contextMenu: (() -> NSMenu)?

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func rightMouseDown(with event: NSEvent) {
    guard let contextMenu else { return super.rightMouseDown(with: event) }
    NSMenu.popUpContextMenu(contextMenu(), with: event, for: self)
  }
}

/// The windows of the islands and of the Dock strip.
@MainActor
enum IslandPanel {
  /// Transparent, non-activating, on every Space, never over fullscreen apps.
  static func make(level: SurfaceLevel = .edge) -> KeyablePanel {
    let panel = KeyablePanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.level = level.windowLevel
    panel.isOpaque = false
    panel.backgroundColor = .clear
    // A window shadow is drawn around the glass's own margins: a second outline, seen as
    // soon as an island moves. Glass has its edge, and the solid looks have the border.
    panel.hasShadow = false
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.isMovable = false
    // Not over fullscreen apps: no `.fullScreenAuxiliary`.
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    return panel
  }

  /// SwiftUI content filling a view that reports the pointer entering and leaving.
  static func host<Content: View>(
    _ root: Content, contextMenu: (() -> NSMenu)? = nil, onHover: @escaping (Bool) -> Void
  ) -> HoverView {
    let hover = HoverView()
    hover.onHover = onHover
    let hosting = FirstClickHostingView(rootView: root)
    hosting.contextMenu = contextMenu
    hosting.translatesAutoresizingMaskIntoConstraints = false
    hover.addSubview(hosting)
    NSLayoutConstraint.activate([
      hosting.leadingAnchor.constraint(equalTo: hover.leadingAnchor),
      hosting.trailingAnchor.constraint(equalTo: hover.trailingAnchor),
      hosting.topAnchor.constraint(equalTo: hover.topAnchor),
      hosting.bottomAnchor.constraint(equalTo: hover.bottomAnchor),
    ])
    return hover
  }
}
