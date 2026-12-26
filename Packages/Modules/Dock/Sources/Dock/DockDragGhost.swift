// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import QuartzCore

/// The tile being dragged, in a window of its own that follows the pointer (phase 3):
/// the bar's window covers only the bar, and a tile dragged off it must stay in sight,
/// with "Remove" above it, as in Apple's Dock. The window never takes a click.
@MainActor
final class DockDragGhost {
  private let window: NSPanel
  private let image = CALayer()
  private let title: TitleBadge
  /// The tile whose image is loaded.
  private(set) var tileID: String?
  /// Room above the image for the title: its height and a gap.
  private static let titleRoom: CGFloat = 32

  init() {
    window = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.ignoresMouseEvents = true
    window.isReleasedWhenClosed = false
    window.hidesOnDeactivate = false
    window.level = NSWindow.Level(rawValue: SurfaceLevel.dock.windowLevel.rawValue + 1)
    window.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .stationary]
    let view = NSView()
    view.wantsLayer = true
    window.contentView = view
    let root = view.layer ?? CALayer()
    image.actions = TileLayers.noActions
    image.contentsGravity = .resizeAspect
    root.addSublayer(image)
    title = TitleBadge(parent: root)
  }

  /// What it shows: an icon's image, or a widget as drawn when the drag began.
  func load(tileID: String, contents: Any?) {
    self.tileID = tileID
    image.contents = contents
    // A spacer has no picture: its outline follows the pointer.
    image.borderWidth = contents == nil ? 1 : 0
    image.borderColor = CGColor(gray: 0.5, alpha: 0.8)
    image.cornerRadius = 8
  }

  /// Centred on `point` (screen coordinates) at the tile's size, faded and titled
  /// "Remove" when a drop there would take the tile out of the dock ("Eject" for a
  /// disk image).
  func show(at point: CGPoint, size: CGSize, removes: Bool, ejects: Bool = false, scale: CGFloat) {
    let text = ejects ? String(localized: "Eject") : String(localized: "Remove")
    let badge = title.size(for: text)
    let width = max(size.width, badge.width)
    let frame = CGRect(
      x: point.x - width / 2, y: point.y - size.height / 2, width: width, height: size.height + Self.titleRoom)
    if window.frame != frame { window.setFrame(frame, display: false) }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    image.frame = CGRect(x: (width - size.width) / 2, y: 0, width: size.width, height: size.height)
    image.contentsScale = scale
    image.opacity = removes ? 0.5 : 0.9
    if removes {
      title.show(text, centeredAt: CGPoint(x: width / 2, y: size.height + 8 + badge.height / 2), scale: scale)
    } else {
      title.hide()
    }
    CATransaction.commit()
    if !window.isVisible { window.orderFrontRegardless() }
  }

  func hide() {
    tileID = nil
    image.contents = nil
    title.hide()
    window.orderOut(nil)
  }
}
