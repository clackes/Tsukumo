// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import QuartzCore

/// A tile being dragged along the bar (phase 3). It becomes active once the pointer
/// has moved a few points from where it was pressed.
struct DockDrag {
  let tileID: String
  /// Index in `content.tiles`.
  let from: Int
  let start: CGPoint
  var isActive = false
  /// Where it lands: an index into the tiles without it.
  var destination: Int
  /// Dropped now, it would leave the dock (off the bar, or over the Trash).
  var removes = false
  /// Dropped now, the app would go into this app folder (DockFix 5.4).
  var intoFolder: String?

  /// Over the middle half of a tile: a drop there goes into it, not beside it.
  static func isOverMiddle(along: Double, offset: Double, length: Double) -> Bool {
    let inner = along - offset
    return inner >= length * 0.25 && inner <= length * 0.75
  }
}

// MARK: Pointer

extension DockBarView {
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let trackingArea { removeTrackingArea(trackingArea) }
    let area = NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self)
    addTrackingArea(area)
    trackingArea = area
  }

  override func mouseEntered(with event: NSEvent) {
    pointerMoved(to: convert(event.locationInWindow, from: nil))
  }

  override func mouseMoved(with event: NSEvent) {
    pointerMoved(to: convert(event.locationInWindow, from: nil))
  }

  /// Along a side edge the grown window is much wider than the bar, to fit the names.
  /// The pointer in that room has left the dock: it may be on an island beside it, and
  /// a name would cover it.
  func isOnBar(_ point: CGPoint) -> Bool {
    guard content.edge != .bottom else { return true }
    let metrics = content.metrics
    return axes.cross(of: point) <= metrics.padding * 2 + metrics.icon * max(metrics.amount, 1)
  }

  func pointerMoved(to point: CGPoint) {
    guard isOnBar(point) else {
      if isHovering { pointerLeft() }
      return
    }
    pointer = point
    guard !isHovering else {
      // Moves come faster than frames: the tiles are placed once per frame, and the tile
      // under the pointer is told then, from where the tiles really are.
      if link == nil { needsLayout = true } else { reportHoveredTile() }
      return
    }
    isHovering = true
    onHover?(true)
    animateFocus(to: 1)
    // A pointer that comes in and stops on a tile sends no move after this: the
    // previews would never hear of that tile (seen live, 22 Dec 2026).
    reportHoveredTile()
  }

  /// Tells the module which tile the pointer rests on, for window previews (phase 5).
  func reportHoveredTile() {
    let index = isHovering && drag?.isActive != true && pressedTileID == nil ? pointer.flatMap(tileIndex(at:)) : nil
    let tile = index.map { displayTiles[$0] }
    guard tile?.id != hoveredTileID else { return }
    let left = hoveredTileID
    hoveredTileID = tile?.id
    onHoverTile?(tile, tile.flatMap { screenRect(forTileID: $0.id) } ?? .zero)
    // A spacer's outline shows while the pointer is on it.
    if [left, tile?.id].contains(where: { $0?.hasPrefix("spacer:") == true }), link == nil { relayout() }
  }

  override func mouseExited(with event: NSEvent) { pointerLeft() }

  private func pointerLeft() {
    // A drag keeps the dock open until the drop.
    if drag?.isActive == true { return }
    isHovering = false
    pressedTileID = nil
    onHover?(false)
    reportHoveredTile()
    animateFocus(to: 0)
  }

  override func mouseDown(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    let index = tileIndex(at: point)
    pressedTileID = index.map { displayTiles[$0].id }
    reportHoveredTile()
    drag = nil
    if let index { _ = beginDrag(tileID: displayTiles[index].id, at: point) }
    relayout()
  }

  /// Arms a drag of a tile pressed at `point` (view coordinates); widgets call it from
  /// their hosting view. Returns false for tiles that stay put.
  @discardableResult
  func beginDrag(tileID: String, at point: CGPoint) -> Bool {
    guard let from = content.tiles.firstIndex(where: { $0.id == tileID }), DockItems.canDrag(content.tiles[from])
    else { return false }
    drag = DockDrag(tileID: tileID, from: from, start: point, destination: from)
    return true
  }

  override func mouseDragged(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    pointer = point
    guard var drag else { return }
    if !drag.isActive {
      guard hypot(point.x - drag.start.x, point.y - drag.start.y) > 4 else { return }
      drag.isActive = true
      pressedTileID = nil
    }
    let target = dropTarget(at: point, excluding: drag.from)
    let tile = content.tiles[drag.from]
    // Over an app folder's middle the layout stays as it is: the app goes in on the drop.
    drag.intoFolder = appFolderTarget(at: point, for: tile)
    if drag.intoFolder == nil {
      // A disk image stays in place and leaves only onto the Trash, which ejects it.
      drag.destination = DockItems.canMove(tile) ? target.destination : drag.from
      drag.removes =
        DockItems.canRemove(tile) && (target.overTrash || (isOffBar(point) && !tile.isDiskImage))
    } else {
      drag.removes = false
    }
    self.drag = drag
    if link == nil { relayout() }
  }

  override func mouseUp(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    if let drag, drag.isActive {
      self.drag = nil
      pressedTileID = nil
      let tile = content.tiles[drag.from]
      if let folder = drag.intoFolder {
        onDropIntoFolder?(tile, folder)
      } else if drag.removes {
        onRemove?(tile)
      } else if drag.destination != drag.from {
        onMove?(drag.from, drag.destination)
      }
      relayout()
      if !bounds.contains(point) { pointerLeftAfterDrag() }
      return
    }
    drag = nil
    defer {
      pressedTileID = nil
      relayout()
    }
    guard let index = tileIndex(at: point), displayTiles[index].id == pressedTileID else { return }
    onClick?(displayTiles[index], event.modifierFlags)
  }

  private func pointerLeftAfterDrag() {
    isHovering = false
    onHover?(false)
    reportHoveredTile()
    animateFocus(to: 0)
  }

  /// Where a tile dragged to `point` lands among the others, and whether the point is
  /// over the Trash. Measured on the resting bar without the dragged tile.
  func dropTarget(at point: CGPoint, excluding from: Int?) -> (destination: Int, overTrash: Bool) {
    var remaining = content.tiles
    if let from, remaining.indices.contains(from) { remaining.remove(at: from) }
    let metrics = content.metrics
    let shapes = remaining.map(\.shape)
    // Where the tiles start as drawn: an end of a full-width bar, or scrolled.
    let start =
      content.scrollRange > 0
      ? restStart
      : DockAlignment.restStart(
        mainLength: axes.mainLength, restLength: Magnification.restLength(shapes: shapes, metrics: metrics),
        barLength: content.barLength, alignment: content.look.alignment)
    let along = axes.main(of: point) - start
    let centers = Magnification.restCenters(shapes: shapes, metrics: metrics)
    var destination = centers.filter { $0 < along }.count
    if remaining.first?.bundleID == DockItems.finder { destination = max(destination, 1) }
    var overTrash = false
    if let trash = remaining.lastIndex(where: { $0.kind == .trash }) {
      overTrash = abs(along - centers[trash]) < metrics.icon / 2 && !isOffBar(point)
      destination = min(destination, trash)
    }
    return (destination, overTrash)
  }

  /// The app folder whose middle an app is dragged over, if any.
  func appFolderTarget(at point: CGPoint, for tile: DockTile) -> String? {
    guard case .app = tile.kind, let layout = currentLayout, let index = tileIndex(at: point),
      case .appFolder(let id, _) = displayTiles[index].kind, layout.slots.indices.contains(index)
    else { return nil }
    let slot = layout.slots[index]
    let along = axes.main(of: point) - (restStart + layout.start)
    return DockDrag.isOverMiddle(along: along, offset: slot.offset, length: slot.length) ? id : nil
  }

  /// Farther from the edge than the bar plus a margin: a drop there removes the tile.
  func isOffBar(_ point: CGPoint) -> Bool {
    axes.cross(of: point) > content.metrics.thickness + 48 || axes.cross(of: point) < -24
  }

  /// Right click and Control-click.
  override func menu(for event: NSEvent) -> NSMenu? {
    let point = convert(event.locationInWindow, from: nil)
    guard let index = tileIndex(at: point) else { return nil }
    return watched(menuProvider?(displayTiles[index]))
  }

  /// The menu tells the bar when it opens and closes.
  private func watched(_ menu: NSMenu?) -> NSMenu? {
    menu?.delegate = menuWatcher
    return menu
  }

  /// A menu, a drag along the bar or a drop on it: the dock stays out meanwhile.
  var isBusy: Bool { menuWatcher.isOpen || drag?.isActive == true || dropGap != nil }

  // MARK: Focus

  /// Eases the magnification in (about 200 ms) or out (about 250 ms), as DockFix's.
  /// The display link lives only for that time (DESIGN.md §5.2 rule 4).
  func animateFocus(to target: Double) {
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || content.metrics.amount <= 1 {
      stopFocusLink()
      focus = target
      relayout()
      if target == 0 { settleIfIdle() }
      return
    }
    focusFrom = focus
    focusTo = target
    focusStart = CACurrentMediaTime()
    focusDuration = target > focus ? 0.2 : 0.25
    guard link == nil else { return }
    let link = displayLink(target: self, selector: #selector(stepFocus(_:)))
    link.preferredFrameRateRange = MotionRate.range(for: self)
    link.add(to: .main, forMode: .common)
    self.link = link
  }

  @objc private func stepFocus(_ link: CADisplayLink) {
    let progress = min(1, (CACurrentMediaTime() - focusStart) / focusDuration)
    let eased = 1 - pow(1 - progress, 3)
    focus = focusFrom + (focusTo - focusFrom) * eased
    relayout()
    guard progress >= 1 else { return }
    stopFocusLink()
    if focus == 0 { settleIfIdle() }
  }

  func stopFocusLink() {
    link?.invalidate()
    link = nil
  }

  /// Tells the controller it may shrink the window: no hover, no ease, no bounce.
  func settleIfIdle() {
    guard !isHovering, link == nil, bounceDelegates.isEmpty else { return }
    onSettle?()
  }

  // MARK: Bounce

  func updateBounces() {
    let wanted =
      content.bounces && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? content.launching : []
    for tile in content.tiles {
      guard let bundleID = tile.bundleID, wanted.contains(bundleID), bounceDelegates[tile.id] == nil else {
        continue
      }
      jump(tileID: tile.id)
    }
  }

  /// One jump for each of these apps' tiles not already jumping, unless Reduce Motion
  /// is on. Returns whether any started.
  func bounceOnce(_ bundleIDs: Set<String>) -> Bool {
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return false }
    let tiles = content.tiles.filter { tile in
      tile.bundleID.map(bundleIDs.contains) == true && bounceDelegates[tile.id] == nil
    }
    tiles.forEach { jump(tileID: $0.id) }
    return !tiles.isEmpty
  }

  /// One jump; at its end another follows if the app is still launching.
  private func jump(tileID: String) {
    guard let layers = layers[tileID] else {
      bounceDelegates[tileID] = nil
      return
    }
    let size = content.edge == .bottom ? layers.icon.frame.height : layers.icon.frame.width
    let animation = Bounce.animation(keyPath: axes.liftKeyPath, height: axes.liftSign * size * 0.57)
    let delegate = BounceDelegate { [weak self] in self?.jumpEnded(tileID: tileID) }
    animation.delegate = delegate
    bounceDelegates[tileID] = delegate
    layers.icon.add(animation, forKey: Bounce.key)
  }

  private func jumpEnded(tileID: String) {
    let tile = content.tiles.first { $0.id == tileID }
    if let bundleID = tile?.bundleID, content.bounces, content.launching.contains(bundleID) {
      jump(tileID: tileID)
    } else {
      bounceDelegates[tileID] = nil
      settleIfIdle()
    }
  }

  // MARK: Accessibility

  func rebuildElements() {
    // A widget's hosting view is its own Accessibility element, with the widget inside.
    for tile in content.tiles where (tile.shape == .app || tile.isSpacer) && elements[tile.id] == nil {
      let element = TileElement()
      element.setAccessibilityRole(.button)
      element.setAccessibilityParent(self)
      element.setAccessibilityIdentifier(tile.id)
      element.onPress = { [weak self] in
        guard let self, let tile = self.content.tiles.first(where: { $0.id == tile.id }) else { return }
        self.onClick?(tile, [])
      }
      element.onShowMenu = { [weak self] in self?.showMenu(forTileID: tile.id) ?? false }
      elements[tile.id] = element
    }
  }

  func updateElementFrames(layout: DockLayout, barStart: Double) {
    for (tile, slot) in zip(displayTiles, layout.slots) {
      guard let element = elements[tile.id] else { continue }
      element.setAccessibilityLabel(tile.isSpacer ? String(localized: "Spacer") : tile.name)
      element.setAccessibilityValue(tile.isRunning ? "running" : nil)
      element.setAccessibilityHelp(tile.badge.map { "Badge \($0)" })
      element.setAccessibilityFrameInParentSpace(
        axes.rect(
          main: barStart + slot.offset, cross: content.metrics.padding, length: slot.length, thickness: slot.size))
    }
  }

  /// Opens a tile's context menu at the tile, as a right click would.
  func showMenu(forTileID id: String) -> Bool {
    guard let index = displayTiles.firstIndex(where: { $0.id == id }), let layout = currentLayout,
      layout.slots.indices.contains(index), let menu = watched(menuProvider?(displayTiles[index]))
    else { return false }
    let slot = layout.slots[index]
    let point = axes.point(
      main: restStart + layout.start + slot.center, cross: content.metrics.padding + slot.size + 4)
    // After the Accessibility call has returned: the menu runs its own tracking loop.
    Task { @MainActor [weak self] in
      guard let self else { return }
      menu.popUp(positioning: nil, at: point, in: self)
    }
    return true
  }

  /// A tile's column on screen, from the layout drawn last, across the whole bar (or the
  /// magnified tile, if taller): the folder grid opens past it, clear of the glass.
  func screenRect(forTileID id: String) -> CGRect? {
    guard let index = displayTiles.firstIndex(where: { $0.id == id }), let layout = currentLayout,
      layout.slots.indices.contains(index), let window
    else { return nil }
    let slot = layout.slots[index]
    let rect = axes.rect(
      main: restStart + layout.start + slot.offset, cross: 0, length: slot.length,
      thickness: max(content.metrics.thickness, content.metrics.padding + slot.size))
    return window.convertToScreen(convert(rect, to: nil))
  }

  override func accessibilityChildren() -> [Any]? {
    content.tiles.compactMap { tile -> Any? in
      tile.widgetID == nil ? elements[tile.id] : widgetHosts[tile.id]
    }
  }
}
