// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import QuartzCore
import SwiftUI

/// Panel root view: detects the mouse passing with an `NSTrackingArea`
/// local to the window, hence no global monitor (DESIGN.md §2.1.1, point 3).
final class IslandContainerView: NSView {
  var onHover: ((Bool) -> Void)?
  /// A dragged file entered (with the position in the view) or left (`nil`).
  var onDragMove: ((CGPoint?) -> Void)?
  var onDrop: (([URL], CGPoint) -> Bool)?

  /// One area for good: `.inVisibleRect` keeps it as big as the view. Replaced at every
  /// frame of a morph, it could report the pointer gone while it was still there, and
  /// the island that a click had just opened closed again.
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    guard trackingAreas.isEmpty else { return }
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
        owner: self
      )
    )
  }

  override func mouseEntered(with event: NSEvent) { onHover?(true) }
  override func mouseExited(with event: NSEvent) { onHover?(false) }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  // MARK: File drop

  private func location(of sender: any NSDraggingInfo) -> CGPoint {
    convert(sender.draggingLocation, from: nil)
  }

  override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
    guard onDrop != nil else { return [] }
    onDragMove?(location(of: sender))
    return .copy
  }

  override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
    guard onDrop != nil else { return [] }
    onDragMove?(location(of: sender))
    return .copy
  }

  override func draggingExited(_ sender: (any NSDraggingInfo)?) { onDragMove?(nil) }

  override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
    let urls =
      sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
      as? [URL] ?? []
    guard !urls.isEmpty else { return false }
    return onDrop?(urls, location(of: sender)) ?? false
  }
}

/// Buttons must respond to the first click even if the app is not active.
final class IslandHostingView<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Owns the island's panel. At rest its frame is that of the visible shape, so clicks on
/// the menu bar items next to the notch are not intercepted (§2.1.1). While the shape moves
/// the window stands still, as large as the movement needs, and the shape changes inside it:
/// a window resized at every frame is laid out twice and loses frames.
@MainActor
final class IslandPanelController: NSObject {
  private struct Morph {
    let from: CGRect
    let target: CGRect
    /// Time spent moving, not the clock's: it starts with the first frame, after the open
    /// island is built, and a late frame moves on by two at most instead of jumping.
    var elapsed: CFTimeInterval = 0
    var lastFrame: CFTimeInterval?
    /// Opening and closing both bounce; closing is shorter and more damped.
    let opening: Bool
    /// The chosen animation speed's stretch (IslandAnimationSpeed.swift).
    var scale = 1.0

    var duration: CFTimeInterval { (opening ? 0.66 : 0.5) * scale }
    var damping: Double { opening ? IslandGeometry.openingDamping : IslandGeometry.closingDamping }
  }

  private var halo: NSPanel?
  private var haloBlur: HaloBlurView?

  /// Present in every Space and above full-screen apps. `.transient` hides
  /// it in Mission Control, so it does not appear in the Spaces' previews.
  static let spaceBehavior: NSWindow.CollectionBehavior = [
    .canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle,
  ]

  private let model: IslandModel
  private let resources: ResourceBag
  private let container = IslandContainerView()
  private let tap: @MainActor () -> Void
  private let hosting: NSView
  private(set) var panel: NSPanel?
  /// Frame of the visible shape on screen.
  private var shape: CGRect = .zero
  private var screenFrame: CGRect = .zero
  private var scale: CGFloat = 2
  private var presentation: IslandPresentation = .collapsed
  private var morph: Morph?
  private var link: CADisplayLink?
  private var linkToken: ResourceBag.Token?

  var onHover: ((Bool) -> Void)? {
    get { container.onHover }
    set { container.onHover = newValue }
  }

  /// Scroll events over the panel, for the two-finger swipes.
  var onScroll: ((NSEvent) -> Void)?

  var onDragMove: ((CGPoint?) -> Void)? {
    get { container.onDragMove }
    set { container.onDragMove = newValue }
  }

  /// Setting it enables file drop on the panel; `nil` disables it.
  var onDrop: (([URL], CGPoint) -> Bool)? {
    get { container.onDrop }
    set {
      container.onDrop = newValue
      if newValue == nil {
        container.unregisterDraggedTypes()
      } else {
        container.registerForDraggedTypes([.fileURL])
      }
    }
  }

  /// Current size of the panel, to place the drop zones.
  var size: CGSize { shape.size }

  /// Current frame of the shape on screen; `nil` if the panel does not exist.
  var frame: CGRect? { panel == nil ? nil : shape }

  init(model: IslandModel, actions: IslandActions, resources: ResourceBag) {
    self.model = model
    self.resources = resources
    tap = actions.tap
    let hosting = IslandHostingView(rootView: IslandView(model: model, actions: actions))
    hosting.sizingOptions = []
    self.hosting = hosting
    super.init()
    container.addSubview(hosting)
    relayout()
    resources.add(.window) { [weak self] in self?.close() }
  }

  /// Recomputes screen and notch (at launch and when the screen configuration changes).
  func relayout() {
    stopMorph()
    // The screen with the notch, otherwise the one with the menu bar.
    guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first else {
      close()
      return
    }
    let notch = IslandGeometry.notch(
      screenFrame: screen.frame,
      safeTop: screen.safeAreaInsets.top,
      leftArea: screen.auxiliaryTopLeftArea,
      rightArea: screen.auxiliaryTopRightArea,
      menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY
    )
    screenFrame = screen.frame
    scale = screen.backingScaleFactor
    model.notch = model.sizeOffsets.closedNotch(notch)
    model.screenFrame = screen.frame

    let panel = panel ?? makePanel()
    if self.panel == nil, attachesToLockScreen { LockScreenSpace.attach([panel]) }
    self.panel = panel
    place(targetFrame(for: presentation), display: true)
    updateVisibility()
  }

  /// Brings the shape to the indicated presentation, animating the frame.
  func apply(_ new: IslandPresentation) {
    guard let panel else { return }
    let target = targetFrame(for: new)
    let goal = morph?.target ?? shape
    // AppKit rounds the window frame to whole points (265.5 becomes 266):
    // a difference under one point is not a shape change and must not start
    // a morph, which for half a second would make the panel transparent to clicks
    // and would make a dragged file get lost.
    guard new != presentation || !IslandGeometry.isSameFrame(target, goal) else { return }
    let shrinking = IslandGeometry.isShrinking(from: goal, to: target)
    presentation = new
    if !model.notch.isPhysical, new != .collapsed, !isSuppressed { panel.orderFrontRegardless() }
    // Closing, it gives the keyboard back to the app in use: only leaving the screen does.
    (panel as? IslandPanel)?.takesKeyboard = new == .expanded
    if new != .expanded, panel.isKeyWindow {
      panel.orderOut(nil)
      panel.orderFrontRegardless()
    }

    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
      stopMorph()
      place(target, display: true)
      updateVisibility()
      return
    }
    // During the collapse clicks pass to whatever is underneath (§2.1.1, point 4). If a
    // collapse is interrupted by a reopening the panel starts receiving them again immediately.
    // Never during a drag: the panel would stop being the destination.
    panel.ignoresMouseEvents = shrinking && !model.isDragging
    let morph = Morph(
      from: shape, target: target, opening: !shrinking,
      scale: model.animationSpeed.factor)
    self.morph = morph
    place(shape, in: IslandGeometry.stage(from: shape, to: target, damping: morph.damping), display: false)
    startLink()
  }

  private func targetFrame(for presentation: IslandPresentation) -> CGRect {
    IslandGeometry.frame(
      for: presentation, notch: model.notch.rect, screenFrame: screenFrame, extraHeight: model.extraHeight,
      offsets: model.sizeOffsets
    )
  }

  private func makePanel() -> NSPanel {
    let panel = IslandPanel(
      contentRect: model.notch.rect,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    panel.level = SurfaceLevel.island.windowLevel
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.isMovable = false
    panel.becomesKeyOnlyIfNeeded = true
    panel.collectionBehavior = IslandPanelController.spaceBehavior
    panel.contentView = container
    panel.onScroll = { [weak self] event in self?.onScroll?(event) }
    panel.onPress = { [weak self] in self?.pressed() }
    return panel
  }

  /// The closed island opens as it is pressed, without waiting for SwiftUI to recognise
  /// a tap in a shape that is still changing. A card's buttons keep their own clicks.
  private func pressed() {
    guard presentation != .expanded, presentation != .alertCard else { return }
    tap()
  }

  /// Out of sight while a full-screen app is in front, when the island is set to hide there.
  var isSuppressed = false {
    didSet { if isSuppressed != oldValue { updateVisibility() } }
  }

  /// Without a notch the panel exists on screen only while it shows something (§2.1.1, point 5).
  private func updateVisibility() {
    guard let panel else { return }
    if !isSuppressed, model.notch.isPhysical || presentation != .collapsed {
      panel.orderFrontRegardless()
    } else {
      panel.orderOut(nil)
    }
  }

  func close() {
    stopMorph()
    halo?.close()
    halo = nil
    haloBlur = nil
    panel?.close()
    panel = nil
  }

  // MARK: Frame and glow

  /// The only point where the shape changes frame: the glow always follows it. The window
  /// is `stage` while the shape moves, and the shape itself at rest.
  private func place(_ shape: CGRect, in stage: CGRect? = nil, display: Bool) {
    guard let panel else { return }
    let stage = stage ?? shape
    if panel.frame != stage { panel.setFrame(stage, display: display) }
    // The window may be rounded to whole points: at rest the shape fills it.
    self.shape = stage == shape ? panel.frame : shape
    hosting.frame = self.shape.offsetBy(dx: -panel.frame.minX, dy: -panel.frame.minY)
    updateHalo(around: self.shape, in: panel.frame)
  }

  /// Blurred glow around the open island. It is a separate window that ignores
  /// the mouse: the panel stays tight to the shape (§2.1.1) and clicks around it
  /// pass to whatever is underneath. It exists on screen only while the island is open.
  private func updateHalo(around frame: CGRect, in stage: CGRect) {
    let openness = IslandGeometry.haloOpacity(height: frame.height, notchHeight: model.notch.rect.height)
    let wanted =
      model.haloEnabled && openness > 0.01 && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    guard wanted, let panel else {
      halo?.orderOut(nil)
      return
    }
    let halo = halo ?? makeHalo()
    self.halo = halo
    let area = IslandGeometry.haloFrame(around: stage)
    if halo.frame != area { halo.setFrame(area, display: false) }
    haloBlur?.draw(radius: model.look.corners)
    haloBlur?.fitMask(to: IslandGeometry.haloFrame(around: frame).offsetBy(dx: -area.minX, dy: -area.minY))
    halo.alphaValue = openness
    if !halo.isVisible { halo.order(.below, relativeTo: panel.windowNumber) }
  }

  /// The windows are in the lock screen's Space only while the screen is
  /// locked. There they are composited above everything, even above the image of
  /// a dragged file, and the system does not consider them drop destinations.
  var attachesToLockScreen = false {
    didSet { if attachesToLockScreen != oldValue { rebuild() } }
  }

  /// Recreates the windows: needed to enter or leave the lock screen's Space.
  func rebuild() {
    close()
    relayout()
  }

  /// Reapplies the glow after a preference change.
  func refreshHalo() {
    guard let panel else { return }
    updateHalo(around: shape, in: panel.frame)
  }

  private func makeHalo() -> NSPanel {
    let size = CGSize(width: 200, height: 100)
    let halo = NSPanel(
      contentRect: CGRect(origin: .zero, size: size),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      // Not deferred: the lock screen's Space needs a valid window number.
      defer: false
    )
    halo.level = SurfaceLevel.island.windowLevel
    halo.isOpaque = false
    halo.backgroundColor = .clear
    halo.hasShadow = false
    halo.ignoresMouseEvents = true
    halo.isReleasedWhenClosed = false
    halo.hidesOnDeactivate = false
    halo.collectionBehavior = IslandPanelController.spaceBehavior

    let blur = HaloBlurView(
      frame: CGRect(origin: .zero, size: size), margin: IslandGeometry.haloMargin,
      radius: model.look.corners
    )
    blur.autoresizingMask = [.width, .height]
    halo.contentView = blur
    haloBlur = blur
    if attachesToLockScreen { LockScreenSpace.attach([halo]) }
    return halo
  }

  // MARK: Morph

  private static let longestStep: CFTimeInterval = 1.0 / 30

  /// The display link lives only during the animation (DESIGN.md §5.2, rule 4).
  private func startLink() {
    guard link == nil else { return }
    let link = container.displayLink(target: self, selector: #selector(step(_:)))
    link.preferredFrameRateRange = MotionRate.range(for: container)
    link.add(to: .main, forMode: .common)
    self.link = link
    linkToken = resources.add(.other) { link.invalidate() }
  }

  private func stopMorph() {
    if let linkToken { resources.cancel(linkToken) }
    linkToken = nil
    link = nil
    morph = nil
    panel?.ignoresMouseEvents = false
  }

  @objc private func step(_ sender: CADisplayLink) {
    guard var morph, let panel else {
      stopMorph()
      return
    }
    let now = CACurrentMediaTime()
    // The first frame already moves: it shows where the shape is by the time it is seen.
    let sinceLast = morph.lastFrame.map { now - $0 } ?? (sender.targetTimestamp - sender.timestamp)
    morph.elapsed += min(max(sinceLast, 0), Self.longestStep)
    morph.lastFrame = now
    self.morph = morph
    let elapsed = morph.elapsed / morph.duration
    guard elapsed < 1 else {
      place(morph.target, display: false)
      stopMorph()
      updateVisibility()
      return
    }
    let frame = IslandGeometry.interpolate(
      from: morph.from,
      to: morph.target,
      progress: IslandGeometry.springProgress(elapsed, damping: morph.damping),
      scale: scale
    )
    place(frame, in: panel.frame, display: false)
  }
}
