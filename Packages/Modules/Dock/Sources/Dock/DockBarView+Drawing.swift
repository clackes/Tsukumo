// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import QuartzCore
import SwiftUI

// MARK: Widgets and the dragged tile (phases 2 and 3)

extension DockBarView {
  /// One hosting view per widget tile, rebuilt when its width or looks change.
  func rebuildWidgetHosts() {
    let wanted = Dictionary(
      content.tiles.compactMap { tile -> (String, DockTile)? in
        tile.widgetID == nil ? nil : (tile.id, tile)
      }
    ) { first, _ in first }
    for (id, host) in widgetHosts {
      guard let tile = wanted[id], case .widget(_, let columns) = tile.kind, columns == host.columns,
        host.rootView.backgroundOpacity == content.widgetOpacity, host.rootView.accent == content.widgetAccent.color,
        host.rootView.showsLevels == content.nowPlayingLevels, host.click == content.widgetClick,
        host.rootView.cornerRadius == content.widgetCorner.map({ CGFloat($0) }),
        host.rootView.glass == content.nowPlayingGlass, host.rootView.musicApp == content.musicApp,
        host.rootView.clockStyle == content.clockStyle, host.rootView.scrollsTitles == content.nowPlayingScrolls,
        host.rootView.showsProgress == content.nowPlayingProgress
      else {
        host.superview?.removeFromSuperview()
        widgetHosts[id] = nil
        widgetScales[id] = nil
        continue
      }
    }
    for tile in content.tiles where widgetHosts[tile.id] == nil {
      guard case .widget(_, let columns) = tile.kind, let view = widgetViewProvider?(tile) else { continue }
      let scale = DockWidgetScale()
      let host = DockWidgetHost(
        rootView: DockWidgetContent(
          scale: scale, base: DockWidgets.baseSize(columns: columns), content: view,
          backgroundOpacity: content.widgetOpacity, accent: content.widgetAccent.color,
          showsLevels: content.nowPlayingLevels, cornerRadius: content.widgetCorner.map { CGFloat($0) },
          glass: content.nowPlayingGlass, musicApp: content.musicApp, clockStyle: content.clockStyle,
          scrollsTitles: content.nowPlayingScrolls, showsProgress: content.nowPlayingProgress))
      host.sizingOptions = []
      host.columns = columns
      host.click = content.widgetClick
      let id = tile.id
      host.menuProvider = { [weak self] in
        guard let self, let tile = self.content.tiles.first(where: { $0.id == id }) else { return nil }
        return self.menuProvider?(tile)
      }
      host.setAccessibilityIdentifier(id)
      let slot = NSView()
      slot.addSubview(host)
      tilesHost.addSubview(slot)
      widgetHosts[id] = host
      widgetScales[id] = scale
    }
  }

  /// A widget's host covers its tile; the content is drawn at the catalog size and
  /// scaled to the tile's side.
  func placeWidget(_ tile: DockTile, rect: CGRect) {
    guard let host = widgetHosts[tile.id] else { return }
    // Most of a magnification only shifts the widgets: their slot moves and SwiftUI, which
    // lays a widget out again whenever its hosting view moves, hears nothing.
    let size = CGSize(width: Self.halfPoint(rect.width), height: Self.halfPoint(rect.height))
    host.superview?.frame = rect
    if host.frame.size != size { host.setFrameSize(size) }
    if host.isHidden { host.isHidden = false }
    let scale = min(size.width, size.height) / WidgetMetrics.cell
    if let model = widgetScales[tile.id], model.value != scale { model.value = scale }
    host.setAccessibilityLabel(tile.name)
  }

  private static func halfPoint(_ length: CGFloat) -> CGFloat { (length * 2).rounded() / 2 }

  /// The tiles to draw and the one being dragged, if any: it leaves its place and,
  /// unless it is about to be removed, takes the place where it would land.
  func tilesForDrawing() -> ([DockTile], DockTile?) {
    if let dropGap {
      // A tile without layers: nothing is drawn there, so it shows as a gap.
      var tiles = content.tiles
      tiles.insert(DockTile(id: "drop-gap", kind: .folder(path: ""), name: ""), at: min(dropGap, tiles.count))
      return (tiles, nil)
    }
    guard let drag, drag.isActive, content.tiles.indices.contains(drag.from) else { return (content.tiles, nil) }
    var tiles = content.tiles
    let dragged = tiles.remove(at: drag.from)
    if !drag.removes { tiles.insert(dragged, at: min(drag.destination, tiles.count)) }
    return (tiles, dragged)
  }

  /// The dragged tile follows the pointer in its own window, above the others; it fades
  /// and says "Remove" over the Trash or off the dock. Its place in the bar stays empty.
  func placeDragged(_ tile: DockTile, size: Double, layers: TileLayers) {
    let ghost = dragGhost ?? DockDragGhost()
    dragGhost = ghost
    if ghost.tileID != tile.id {
      ghost.load(tileID: tile.id, contents: tile.widgetID == nil ? layers.icon.contents : widgetSnapshot(tile.id))
    }
    layers.icon.isHidden = true
    layers.dot.isHidden = true
    widgetHosts[tile.id]?.isHidden = true
    guard let pointer, let window else { return }
    let length = Magnification.restWidth(tile.shape, metrics: content.metrics) * size / content.metrics.icon
    let tileSize = content.edge == .bottom ? CGSize(width: length, height: size) : CGSize(width: size, height: length)
    ghost.show(
      at: window.convertPoint(toScreen: convert(pointer, to: nil)), size: tileSize, removes: drag?.removes == true,
      ejects: tile.isDiskImage, scale: window.backingScaleFactor)
  }

  /// New pictures for these apps' tiles: Calendar and Clock when their time comes.
  func reloadImages(ofBundleIDs bundleIDs: Set<String>) {
    for tile in content.tiles {
      let owner: String? =
        switch tile.kind {
        case .app(let bundleID): bundleID
        case .window(_, let bundleID): bundleID
        case .trash: DockCustomIcons.trashKey
        default: nil
        }
      guard let owner, bundleIDs.contains(owner) else { continue }
      reloadImage(forTileID: tile.id)
    }
  }

  /// The app's badge at the icon's top right, a capsule that grows with its text and
  /// with the icon under the pointer (phase 4).
  /// Apple's badge label on the icon, as the badges' look says: the count (capped) or
  /// a dot alone, with or without the white outline.
  func placeBadge(_ label: String?, bundleID: String? = nil, layers: TileLayers) {
    guard let label, !label.isEmpty else {
      layers.badge.isHidden = true
      return
    }
    let look = content.badges
    let text = look.text(label, bundleID: bundleID)
    let isDot = look.style(for: bundleID) == .dot
    let icon = layers.icon.bounds
    let side = min(icon.width, icon.height)
    let height = (isDot ? max(8, side * 0.2) : max(14, side * 0.36)) * look.scale
    let font = NSFont.systemFont(ofSize: height * 0.62, weight: .semibold)
    let textWidth = ceil((text as NSString).size(withAttributes: [.font: font]).width)
    let width = min(max(height, textWidth + height * 0.5), icon.width + height * 0.2)
    layers.badge.frame = look.corner.frame(
      of: CGSize(width: width, height: height), on: icon.size, edge: content.edge)
    layers.badge.cornerRadius = height / 2
    layers.badge.backgroundColor = look.cgColor
    layers.badge.borderColor = CGColor(gray: 1, alpha: 1)
    layers.badge.borderWidth = look.border ? max(1, (height * 0.08).rounded()) : 0
    layers.badgeText.isHidden = isDot
    let lineHeight = ceil(font.ascender - font.descender)
    layers.badgeText.frame = CGRect(x: 0, y: (height - lineHeight) / 2, width: width, height: lineHeight)
    if layers.badgeDrawn?.text != text || layers.badgeDrawn?.height != Int(height) {
      // A count that changes at the same size rolls to the new one, as DockFix's digits.
      if let drawn = layers.badgeDrawn, drawn.height == Int(height), !layers.badge.isHidden,
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      {
        layers.badgeText.add(BadgeRoll.transition(from: drawn.text, to: text), forKey: "roll")
      }
      layers.badgeText.contentsScale = window?.backingScaleFactor ?? 2
      layers.badgeText.truncationMode = .end
      layers.badgeText.string = NSAttributedString(
        string: text, attributes: [.font: font, .foregroundColor: NSColor.white])
      layers.badgeDrawn = (text, Int(height))
    }
    layers.badge.isHidden = false
  }

  /// A widget as drawn now, for the dragged tile's window.
  private func widgetSnapshot(_ id: String) -> CGImage? {
    guard let host = widgetHosts[id], let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
      return nil
    }
    host.cacheDisplay(in: host.bounds, to: rep)
    return rep.cgImage
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if window == nil { dragGhost?.hide() }
  }
}

// MARK: Looks (phase 5)

extension DockBarView {
  /// How strongly a tint colours the glass: a layer of the colour at this opacity.
  static let glassTint = 0.35

  /// The bar's ink (opaque; the open apps' mark takes its own opacity from the look)
  /// and the divider's colour, in the current appearance or on the solid style's or
  /// the shelf's own colour. The shelf's dividers stand on the desktop, above the floor:
  /// a grey that shows on any.
  func layerColors() -> (CGColor, CGColor) {
    if let ink = content.look.ownInk(on: content.edge) {
      let onShelf = content.look.drawnStyle(on: content.edge) == .shelf
      return (ink, onShelf ? CGColor(gray: 0.6, alpha: 0.7) : ink.copy(alpha: 0.25) ?? ink)
    }
    var colors = (NSColor.labelColor.cgColor, NSColor.separatorColor.cgColor)
    effectiveAppearance.performAsCurrentDrawingAppearance {
      colors = (
        NSColor.labelColor.withAlphaComponent(1).cgColor, NSColor.labelColor.withAlphaComponent(0.25).cgColor
      )
    }
    return colors
  }

  /// Frames the glass and the plate for the bar, and sets up their material, tint,
  /// opacity and border when the look or the appearance changed. During the
  /// magnification only the frames change.
  func applyLook(barRect: CGRect, radius: CGFloat) {
    glass.frame = barRect
    glass.cornerRadius = radius
    plate.frame = barRect
    plate.cornerRadius = radius
    if placeShelf(barRect: barRect) { return }
    let look = content.look
    let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let applied = AppliedLook(look: look, dark: dark, edge: content.edge)
    if appliedLook == applied { return }
    appliedLook = applied
    let tint = look.tint.flatMap(DockColor.components).map {
      CGColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: 1)
    }
    glass.isHidden = look.style == .solid
    glass.style = look.style == .clear ? .clear : .regular
    // The regular glass turns its `tintColor` grey in a window that is never key, as the
    // dock's (checked on 22 Dec 2026): the plate above it carries the tint instead.
    glass.tintColor = nil
    glass.alphaValue = look.opacity
    var base = tint ?? NSColor.windowBackgroundColor.cgColor
    var ink = NSColor.labelColor.cgColor
    effectiveAppearance.performAsCurrentDrawingAppearance {
      base = tint ?? NSColor.windowBackgroundColor.cgColor
      ink = NSColor.labelColor.cgColor
    }
    ink = look.ownInk(on: content.edge) ?? ink
    let alpha = look.style == .solid ? look.opacity : Self.glassTint * look.opacity
    let fill = look.style == .solid ? base.copy(alpha: alpha) : tint?.copy(alpha: alpha)
    // DockFix's two-tone bar: the tint runs into the second one along the bar.
    if let fill, tint != nil, let rgb = look.tintEnd.flatMap(DockColor.components) {
      let end = CGColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: alpha)
      let ends = DockLook.gradientEnds(edge: content.edge)
      plate.colors = [fill, end]
      plate.startPoint = ends.start
      plate.endPoint = ends.end
      plate.backgroundColor = nil
    } else {
      plate.colors = nil
      plate.backgroundColor = fill
    }
    plate.borderWidth = look.border ? 1 : 0
    plate.borderColor = ink.copy(alpha: 0.22)
  }
}
