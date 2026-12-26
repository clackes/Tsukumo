// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import QuartzCore
import SwiftUI

/// The dock's bar: a Liquid Glass background and one Core Animation layer per tile,
/// laid out by `Magnification` (DESIGN.md §2.2.3). The pointer comes from a tracking
/// area on this view, never from a global monitor. At rest nothing runs: the display
/// link exists only while the magnification eases in or out.
@MainActor
final class DockBarView: NSView {
  struct Content: Equatable {
    var tiles: [DockTile] = []
    var metrics = DockSettings().metrics()
    var edge = DockEdge.bottom
    var showsTitles = true
    var bounces = true
    var launching: Set<String> = []
    var trashIsFull = false
    var widgetOpacity = DockSettings().widgetOpacity
    var widgetAccent = DockSettings().widgetAccent
    /// Widgets are built again when it changes: each gets the click action at creation.
    var widgetClick = DockSettings().widgetClick
    var nowPlayingLevels = false
    var nowPlayingGlass = false
    var musicApp = MusicApp.automatic
    var clockStyle = DockClockStyle()
    var nowPlayingScrolls = true
    var nowPlayingProgress = true
    var look = DockLook()
    var badges = DockBadgeLook()
    var titleSize = DockTitleSize.medium
    /// The glass's length when it runs edge to edge; nil when it fits the tiles.
    var barLength: Double?
    /// The widgets' corners at the catalog's size (DockTileCorners.swift); nil for their own.
    var widgetCorner: Double?
    /// How far the tiles can scroll (DockBarScroll.swift); 0 when they fit.
    var scrollRange = 0.0
  }

  var content = Content() {
    didSet { contentChanged(from: oldValue) }
  }
  /// The image for a tile at a size in pixels.
  var iconProvider: ((DockTile, CGFloat) -> CGImage?)?
  var onHover: ((Bool) -> Void)?
  /// The magnification has eased out and no tile bounces: the window may shrink.
  var onSettle: (() -> Void)?
  /// A click on a tile, with the modifiers it carried (none from Accessibility).
  var onClick: ((DockTile, NSEvent.ModifierFlags) -> Void)?
  /// Scrolling up on a running app's tile (DockFix's "Scroll up to reveal windows").
  var onScrollUp: ((DockTile) -> Void)?
  var scrollReveal = ScrollReveal()
  var menuProvider: ((DockTile) -> NSMenu?)?
  /// Knows whether a tile's menu is open: auto-hide waits for it to close.
  let menuWatcher = DockMenuWatcher()
  /// A widget tile's view at its catalog size; nil while its module is off.
  var widgetViewProvider: ((DockTile) -> AnyView?)?
  var widgetHosts: [String: DockWidgetHost] = [:]
  var widgetScales: [String: DockWidgetScale] = [:]
  /// The tile the pointer rests on changed (nil: none), with its column on screen (phase 5).
  var onHoverTile: ((DockTile?, CGRect) -> Void)?
  var hoveredTileID: String?
  /// Window previews cover the place of the tile's title: it is not drawn meanwhile.
  var suppressesTitle = false {
    didSet { if suppressesTitle != oldValue { relayout() } }
  }
  /// A tile dropped elsewhere along the bar: its index in `content.tiles` and where it
  /// lands among the others.
  var onMove: ((Int, Int) -> Void)?
  /// A tile dragged off the dock or onto the Trash.
  var onRemove: ((DockTile) -> Void)?
  /// An app dropped on an app folder: the app and the folder's id.
  var onDropIntoFolder: ((DockTile, String) -> Void)?
  var drag: DockDrag? {
    didSet {
      if drag?.isActive != true, oldValue?.isActive == true { dragGhost?.hide() }
    }
  }
  /// The dragged tile's own window: the bar's window covers only the bar.
  var dragGhost: DockDragGhost?
  var widgetPress: WidgetPress?
  /// Files from another app dropped on the dock, what to do with them, and whether
  /// the user asked for copies (⌥).
  var onDrop: (([URL], DockDrop, Bool) -> Void)?
  var pendingDrop: DockDrop?
  /// Where dragged apps or a folder would join: a gap opens there.
  var dropGap: Int?
  /// The tiles in the order drawn: `content.tiles`, with a dragged tile where it would land.
  private(set) var displayTiles: [DockTile] = []

  let glass = NSGlassEffectView()
  /// Below the tiles: the bar's colour in the solid style, and its border.
  let plate = CAGradientLayer()
  /// The 3D Shelf's floor, in place of the glass and the plate (DockShelf.swift).
  var shelf: DockShelfLayer?
  /// The Image mark's picture (DockMarkPicture.swift).
  private var markPicture = DockMarkPicture()
  /// The look the glass and the plate were last set up for, with the appearance.
  var appliedLook: AppliedLook?

  /// What the glass and the plate were last set up for.
  struct AppliedLook: Equatable {
    var look: DockLook
    var dark: Bool
    var edge: DockEdge
  }
  let tilesHost = NSView()
  var layers: [String: TileLayers] = [:]
  var title: TitleBadge?
  var elements: [String: TileElement] = [:]
  var bounceDelegates: [String: BounceDelegate] = [:]

  var pointer: CGPoint?
  var isHovering = false
  var focus = 0.0
  var focusFrom = 0.0
  var focusTo = 0.0
  var focusStart: CFTimeInterval = 0
  var focusDuration = 0.2
  var link: CADisplayLink?
  var trackingArea: NSTrackingArea?
  var pressedTileID: String?
  /// The layout drawn last, kept for hit testing.
  var currentLayout: DockLayout?
  var restStart = 0.0
  /// How far the tiles have scrolled toward the bar's end (DockBarScroll.swift).
  var scrollOffset = 0.0

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    addSubview(glass)
    tilesHost.wantsLayer = true
    tilesHost.frame = bounds
    tilesHost.autoresizingMask = [.width, .height]
    addSubview(tilesHost)
    plate.cornerCurve = .continuous
    plate.zPosition = Self.backdropDepth
    tilesHost.layer?.insertSublayer(plate, at: 0)
    if let host = tilesHost.layer { title = TitleBadge(parent: host) }
    setAccessibilityElement(true)
    setAccessibilityRole(.list)
    setAccessibilityLabel("Dock")
    registerForDrops()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  override var isFlipped: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  var axes: DockAxes { DockAxes(edge: content.edge, bounds: bounds) }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    relayout()
  }

  /// A pointer that moved since the last frame.
  override func layout() {
    super.layout()
    guard isHovering, link == nil else { return }
    relayout()
    reportHoveredTile()
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    reloadImages(force: true)
    relayout()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    appliedLook = nil
    relayout()
  }

  private func contentChanged(from old: Content) {
    guard content != old else { return }
    if content.tiles.map(\.id) != old.tiles.map(\.id) { drag = nil }
    if content.needsNewLayers(after: old) { rebuildLayers() }
    reloadImages(
      force: content.metrics.icon != old.metrics.icon || content.metrics.amount != old.metrics.amount
        || content.look.iconShape != old.look.iconShape || content.look.tileCorners != old.look.tileCorners)
    if content.trashIsFull != old.trashIsFull { reloadImage(forTileID: "trash") }
    // A hidden or minimised app's icon turns grey and back.
    let wasGray = Dictionary(old.tiles.map { ($0.id, $0.iconIsGray) }, uniquingKeysWith: { first, _ in first })
    for tile in content.tiles where tile.iconIsGray != (wasGray[tile.id] ?? false) {
      reloadImage(forTileID: tile.id)
    }
    updateBounces()
    relayout()
  }

  // MARK: Layers

  private func rebuildLayers() {
    guard let host = tilesHost.layer else { return }
    let ids = Set(content.tiles.map(\.id))
    for (id, tile) in layers where !ids.contains(id) {
      tile.remove()
      layers[id] = nil
      elements[id] = nil
    }
    for tile in content.tiles where layers[tile.id] == nil {
      layers[tile.id] = TileLayers(parent: host)
    }
    rebuildWidgetHosts()
    if let title { host.addSublayer(title.layer) }
    rebuildElements()
  }

  private var imagePixels: CGFloat {
    let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    return ceil(content.metrics.icon * content.metrics.amount * scale)
  }

  private func reloadImages(force: Bool) {
    let pixels = imagePixels
    for tile in content.tiles where tile.shape == .app {
      guard let layers = layers[tile.id], force || layers.imagePixels != pixels else { continue }
      layers.icon.contents = iconProvider?(tile, pixels)
      layers.imagePixels = pixels
    }
  }

  func reloadImage(forTileID id: String) {
    guard let tile = content.tiles.first(where: { $0.id == id }), let layers = layers[id] else { return }
    layers.icon.contents = iconProvider?(tile, imagePixels)
  }

  // MARK: Layout

  /// Places the glass and every tile for the current pointer and focus.
  func relayout() {
    let metrics = content.metrics
    let (tiles, dragged) = tilesForDrawing()
    displayTiles = tiles
    let shapes = tiles.map(\.shape)
    let axes = axes
    let restLength = Magnification.restLength(shapes: shapes, metrics: metrics)
    restStart = DockAlignment.restStart(
      mainLength: axes.mainLength, restLength: restLength, barLength: content.barLength,
      alignment: content.look.alignment)
    let visibleLength = scrolledStart(restLength: restLength)
    let pointerAlong = focus > 0 ? pointer.map { axes.main(of: $0) - restStart } : nil
    let layout = Magnification.layout(shapes: shapes, metrics: metrics, pointer: pointerAlong, focus: focus)
    currentLayout = layout
    let barStart = restStart + layout.start
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let barRect =
      (content.barLength ?? visibleLength).map { length in
        axes.rect(main: (axes.mainLength - length) / 2, cross: 0, length: length, thickness: metrics.thickness)
      } ?? axes.rect(main: barStart, cross: 0, length: layout.length, thickness: metrics.thickness)
    applyLook(barRect: barRect, radius: min(content.look.corners, metrics.thickness / 2))
    clipTiles(to: visibleLength)
    let colors = layerColors()
    for (tile, slot) in zip(tiles, layout.slots) {
      guard let layers = layers[tile.id] else { continue }
      if tile.id == dragged?.id {
        placeDragged(tile, size: slot.size, layers: layers)
      } else {
        place(tile, slot: slot, barStart: barStart, layers: layers, colors: colors)
      }
    }
    if let dragged, drag?.removes == true, let layers = layers[dragged.id] {
      placeDragged(dragged, size: metrics.icon, layers: layers)
    }
    updateTitle(layout: layout, barStart: barStart)
    CATransaction.commit()
    updateElementFrames(layout: layout, barStart: barStart)
  }

  private func place(
    _ tile: DockTile, slot: DockLayout.Slot, barStart: Double, layers: TileLayers, colors: (CGColor, CGColor)
  ) {
    let metrics = content.metrics
    let main = barStart + slot.offset
    layers.badge.isHidden = true
    if tile.isDivider {
      layers.icon.contents = nil
      layers.icon.backgroundColor = colors.1
      layers.icon.frame = axes.rect(
        main: main + slot.length / 2 - 0.5, cross: metrics.padding + metrics.icon * 0.1, length: 1,
        thickness: slot.size)
      layers.dot.isHidden = true
      return
    }
    if tile.isSpacer {
      // Across the bar it keeps the resting icon's size: the outline stays on the glass.
      placeSpacer(
        tile, rect: axes.rect(main: main, cross: metrics.padding, length: slot.length, thickness: metrics.icon),
        layers: layers, color: colors.1)
      return
    }
    if tile.widgetID != nil {
      layers.icon.isHidden = true
      layers.dot.isHidden = true
      placeWidget(tile, rect: axes.rect(main: main, cross: metrics.padding, length: slot.length, thickness: slot.size))
      return
    }
    layers.icon.isHidden = false
    layers.icon.zPosition = 0
    layers.icon.frame = axes.rect(main: main, cross: metrics.padding, length: slot.length, thickness: slot.size)
    let isTarget = drag?.intoFolder.map(DockAppFolder.tileID) == tile.id
    layers.icon.opacity = pressedTileID == tile.id || isTarget ? 0.7 : Float(tile.iconOpacity)
    placeBadge(tile.badge, bundleID: tile.bundleID, layers: layers)
    // A hidden app gets DockFix's ring; the front app a larger, opaque mark (or their own).
    let mark = content.look.mark(front: tile.isFrontmost, hidden: tile.isAppHidden, minimized: tile.isAppMinimized)
    let picture = mark.style == .image ? markPicture.picture(at: content.look.markImage) : nil
    guard tile.isRunning,
      let shape = IndicatorShape.make(
        mark.style == .image && picture == nil ? .dot : mark.style, main: main, length: slot.length, size: slot.size,
        padding: metrics.padding, scale: mark.scale,
        spacing: metrics.spacing)
    else {
      layers.dot.isHidden = true
      return
    }
    layers.showIndicator(
      shape, frame: axes.rect(main: shape.main, cross: shape.cross, length: shape.length, thickness: shape.thickness),
      color: content.look.ink(mark, over: colors.0), picture: picture)
  }

  /// A spacer is empty room. While the pointer is on it, or a tile is being dragged,
  /// its outline shows (DockFix shows spacers as outlines while editing), so it can
  /// be found for its menu.
  private func placeSpacer(_ tile: DockTile, rect: CGRect, layers: TileLayers, color: CGColor) {
    layers.dot.isHidden = true
    layers.icon.contents = nil
    layers.icon.frame = rect.insetBy(dx: 1, dy: 1)
    layers.icon.cornerRadius = min(rect.width, rect.height) * 0.2
    layers.icon.borderColor = color
    layers.icon.borderWidth = 1
    layers.icon.isHidden = !(hoveredTileID == tile.id || drag?.isActive == true)
  }

  /// The tile under the pointer, from the layout drawn last.
  func tileIndex(at point: CGPoint) -> Int? {
    guard let layout = currentLayout else { return nil }
    let along = axes.main(of: point) - (restStart + layout.start)
    let half = content.metrics.spacing / 2
    return layout.slots.indices.first { index in
      let slot = layout.slots[index]
      return displayTiles.indices.contains(index) && !displayTiles[index].isDivider && along >= slot.offset - half
        && along < slot.offset + slot.length + half
    }
  }

  private func updateTitle(layout: DockLayout, barStart: Double) {
    guard let title else { return }
    // The gap for a drop has no name.
    guard drag?.isActive != true, content.showsTitles, !suppressesTitle, isHovering,
      focus > 0.5 || content.metrics.amount <= 1,
      let pointer, let index = tileIndex(at: pointer), !displayTiles[index].name.isEmpty
    else {
      title.hide()
      return
    }
    let slot = layout.slots[index]
    let name = displayTiles[index].name
    title.nameSize = content.titleSize
    let size = title.size(for: name)
    let halfAcross = content.edge == .bottom ? size.height / 2 : size.width / 2
    let center = axes.point(
      main: barStart + slot.center, cross: content.metrics.padding + slot.size + 8 + halfAcross)
    title.show(name, centeredAt: center, scale: window?.backingScaleFactor ?? 2)
  }

}

extension DockBarView.Content {
  /// Whether the tiles' layers and the widgets are built again: other tiles, or a
  /// widget option each widget gets at creation.
  func needsNewLayers(after old: Self) -> Bool {
    tiles.map(\.id) != old.tiles.map(\.id) || tiles.map(\.kind) != old.tiles.map(\.kind)
      || widgetOpacity != old.widgetOpacity || widgetAccent != old.widgetAccent || widgetClick != old.widgetClick
      || nowPlayingLevels != old.nowPlayingLevels || widgetCorner != old.widgetCorner
      || nowPlayingGlass != old.nowPlayingGlass || musicApp != old.musicApp || clockStyle != old.clockStyle
      || nowPlayingScrolls != old.nowPlayingScrolls || nowPlayingProgress != old.nowPlayingProgress
  }

  /// What the bar draws, from the dock's settings and its state now.
  init(
    settings: DockSettings, tiles: [DockTile], metrics: DockMetrics, launching: Set<String>, trashIsFull: Bool,
    barLength: Double? = nil, scrollRange: Double = 0
  ) {
    self.init(
      tiles: tiles, metrics: metrics, edge: settings.edge, showsTitles: settings.showsTitles,
      bounces: settings.bounces, launching: launching, trashIsFull: trashIsFull,
      widgetOpacity: settings.widgetOpacity, widgetAccent: settings.widgetAccent, widgetClick: settings.widgetClick,
      nowPlayingLevels: settings.nowPlayingLevels, look: settings.look, badges: settings.badges,
      titleSize: settings.titleSize, barLength: barLength, widgetCorner: settings.widgetCorner)
    nowPlayingGlass = settings.nowPlayingGlass
    musicApp = settings.musicApp
    clockStyle = settings.clockStyle
    nowPlayingScrolls = settings.nowPlayingScrolls
    nowPlayingProgress = settings.nowPlayingProgress
    self.scrollRange = scrollRange
  }
}
