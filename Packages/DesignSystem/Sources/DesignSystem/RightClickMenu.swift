// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

/// A menu item that runs a closure.
public final class ActionMenuItem: NSMenuItem {
  private let handler: @MainActor @Sendable () -> Void

  public init(_ title: String, handler: @escaping @MainActor @Sendable () -> Void) {
    self.handler = handler
    super.init(title: title, action: #selector(run), keyEquivalent: "")
    target = self
  }

  @available(*, unavailable)
  public required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  /// Menus run on the main thread.
  @objc private func run() {
    let handler = handler
    MainActor.assumeIsolated { handler() }
  }
}

/// A right-click (or ⌃-click) menu for a view in the islands, where SwiftUI's
/// `.contextMenu` does not open. The view under it takes only those clicks: hovering,
/// clicking, scrolling and dragging reach the SwiftUI content as before.
struct RightClickMenu: NSViewRepresentable {
  let items: @MainActor () -> [NSMenuItem]

  func makeNSView(context: Context) -> RightClickView { RightClickView() }

  func updateNSView(_ view: RightClickView, context: Context) { view.items = items }
}

final class RightClickView: NSView {
  var items: (@MainActor () -> [NSMenuItem])?

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard let event = NSApp.currentEvent, Self.opensMenu(event) else { return nil }
    return super.hitTest(point)
  }

  override func rightMouseDown(with event: NSEvent) { showMenu(for: event) }

  override func mouseDown(with event: NSEvent) { showMenu(for: event) }

  private func showMenu(for event: NSEvent) {
    guard let items else { return }
    let menu = NSMenu()
    for item in items() { menu.addItem(item) }
    NSMenu.popUpContextMenu(menu, with: event, for: self)
  }

  private static func opensMenu(_ event: NSEvent) -> Bool {
    switch event.type {
    case .rightMouseDown, .rightMouseUp: true
    case .leftMouseDown, .leftMouseUp: event.modifierFlags.contains(.control)
    default: false
    }
  }
}

extension View {
  /// See ``RightClickMenu``.
  public func rightClickMenu(_ items: @escaping @MainActor () -> [NSMenuItem]) -> some View {
    overlay(RightClickMenu(items: items))
  }
}
