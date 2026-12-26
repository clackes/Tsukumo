// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import PrivateBridges
import ScreenCaptureKit
import SwiftUI

/// One window's picture in the previews.
struct DockWindowPicture: Identifiable {
  let id: CGWindowID
  let title: String
  /// Nil when the window could not be pictured: the card shows the app's icon.
  let image: CGImage?
  /// The card's size in points, the window's shape fitted in `DockPreviews.cardSize`.
  let size: CGSize
  var isMinimized = false
  /// The window for Accessibility (raise, close, minimise, full screen); nil without
  /// the permission.
  var element: AXUIElement?
}

/// Pictures of a running app's windows while the pointer rests on its tile (DESIGN.md
/// §2.2.3, phase 5); a click on one brings that window forward. They need Screen
/// Recording: without it nothing is captured and nothing asks for it, the only request
/// is Settings' button. Pictures are taken once per hover, kept in memory while shown,
/// and never saved; nothing runs while no preview is wanted.
@MainActor
final class DockPreviews {
  static let hideDelay: Duration = .milliseconds(300)
  static let largestCount = 6
  static let cardSize = CGSize(width: 220, height: 140)

  var isEnabled = true
  /// How long the pointer rests on a tile before the previews show (a setting).
  var delay: Duration = .milliseconds(600)
  var edge = DockEdge.bottom
  /// The buttons on a card (DockFix's "window preview controls", a setting).
  var controls = DockWindowAction.allCases
  /// The previews appeared or went: the bar hides the tile's title under them.
  var onVisibilityChange: ((Bool) -> Void)?
  private var panel: DockPreviewPanel?
  private var pending: Task<Void, Never>?
  private var hiding: Task<Void, Never>?
  private var shownBundleID: String?
  private var pointerInPanel = false
  /// Pictures taken again after a card's button changed a window.
  private var refreshing: Task<Void, Never>?

  var isShowing: Bool { panel != nil }

  /// Screen Recording, checked without a prompt.
  static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

  /// The pointer rests on a tile (nil: on none, or it left the bar). `anchor` is the
  /// tile's column on screen.
  func hover(_ tile: DockTile?, anchor: CGRect) {
    guard let tile, case .app(let bundleID) = tile.kind, tile.isRunning, isEnabled, Self.isAllowed else {
      pending?.cancel()
      pending = nil
      if isShowing { scheduleHide() }
      return
    }
    hiding?.cancel()
    hiding = nil
    if shownBundleID == bundleID, isShowing { return }
    pending?.cancel()
    let wait = isShowing ? Duration.milliseconds(120) : delay
    pending = Task { [weak self] in
      try? await Task.sleep(for: wait)
      guard !Task.isCancelled else { return }
      await self?.show(bundleID: bundleID, anchor: anchor)
    }
  }

  func hide() {
    pending?.cancel()
    pending = nil
    refreshing?.cancel()
    refreshing = nil
    hiding?.cancel()
    hiding = nil
    shownBundleID = nil
    pointerInPanel = false
    guard let panel else { return }
    panel.orderOut(nil)
    panel.close()
    self.panel = nil
    onVisibilityChange?(false)
  }

  private func scheduleHide() {
    guard hiding == nil, !pointerInPanel else { return }
    hiding = Task { [weak self] in
      try? await Task.sleep(for: Self.hideDelay)
      guard !Task.isCancelled else { return }
      self?.hiding = nil
      self?.hide()
    }
  }

  private func show(bundleID: String, anchor: CGRect) async {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return }
    let pid = app.processIdentifier
    let pictures = await Self.capture(pid: pid)
    guard !Task.isCancelled else { return }
    guard !pictures.isEmpty else {
      hide()
      return
    }
    let view = DockPreviewView(
      pictures: pictures,
      appIcon: app.icon ?? NSImage(),
      controls: controls,
      onPick: { [weak self] picture in
        self?.hide()
        if let element = picture.element {
          DockWindows.raise(
            DockWindows.Window(element: element, title: picture.title, isMinimized: picture.isMinimized), pid: pid)
        } else {
          Self.raise(windowID: picture.id, title: picture.title, pid: pid)
        }
      },
      onAction: { [weak self] picture, action in
        self?.perform(action, on: picture, bundleID: bundleID, anchor: anchor)
      },
      onHover: { [weak self] inside in
        guard let self else { return }
        self.pointerInPanel = inside
        if inside {
          self.hiding?.cancel()
          self.hiding = nil
        } else {
          self.scheduleHide()
        }
      })
    let wasShowing = isShowing
    panel?.orderOut(nil)
    panel?.close()
    let panel = DockPreviewPanel.make(content: view)
    panel.setFrame(DockPopover.frame(size: panel.frame.size, tileRect: anchor, edge: edge), display: true)
    panel.orderFrontRegardless()
    self.panel = panel
    shownBundleID = bundleID
    if !wasShowing { onVisibilityChange?(true) }
  }

  /// A card's button changed a window: closing or minimising takes the pictures again
  /// once the window has settled; full screen moves it to its own desktop, so the
  /// previews go.
  private func perform(_ action: DockWindowAction, on picture: DockWindowPicture, bundleID: String, anchor: CGRect) {
    guard let element = picture.element else { return }
    DockWindows.perform(action, on: element)
    guard action != .fullScreen else {
      hide()
      return
    }
    refreshing?.cancel()
    // Minimising animates for about half a second: until it ends the window is
    // neither on screen nor minimised, and its card would drop out (seen live).
    let settle: Duration = action == .minimize ? .milliseconds(900) : .milliseconds(450)
    refreshing = Task { [weak self] in
      try? await Task.sleep(for: settle)
      guard !Task.isCancelled, let self, self.shownBundleID == bundleID, self.isShowing else { return }
      await self.show(bundleID: bundleID, anchor: anchor)
    }
  }

  /// Whether a window gets a card: a normal window, not tiny, on screen or minimised
  /// (windows on other desktops are left out).
  static func isPreviewed(layer: Int, size: CGSize, isOnScreen: Bool, isMinimized: Bool) -> Bool {
    layer == 0 && size.width >= 80 && size.height >= 60 && (isOnScreen || isMinimized)
  }

  /// The app's windows on the current desktop, then its minimised ones, as small
  /// pictures. Accessibility tells which are minimised and gives each its element.
  static func capture(pid: pid_t) async -> [DockWindowPicture] {
    guard isAllowed,
      let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
    else { return [] }
    // Minimised windows of any kind: a minimised Finder window reports itself as a
    // dialog, which the list of standard windows leaves out (seen live, 22 Dec 2026).
    var elements: [CGWindowID: DockWindows.Window] = [:]
    for window in DockWindows.windows(of: pid) + DockWindows.minimizedWindows(of: pid) {
      if let id = AccessibilityBridge.windowID(of: window.element) { elements[id] = window }
    }
    let windows = content.windows.filter { window in
      window.owningApplication?.processID == pid
        && isPreviewed(
          layer: window.windowLayer, size: window.frame.size, isOnScreen: window.isOnScreen,
          isMinimized: elements[window.windowID]?.isMinimized == true)
    }
    let ordered = windows.filter(\.isOnScreen) + windows.filter { !$0.isOnScreen }
    var pictures: [DockWindowPicture] = []
    for window in ordered.prefix(largestCount) {
      let known = elements[window.windowID]
      let size = cardSize(for: window.frame.size)
      let configuration = SCStreamConfiguration()
      configuration.width = Int(size.width * 2)
      configuration.height = Int(size.height * 2)
      configuration.showsCursor = false
      configuration.ignoreShadowsSingleWindow = true
      let filter = SCContentFilter(desktopIndependentWindow: window)
      // A window that cannot be pictured still gets a card, with the app's icon.
      let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
      let title = window.title.flatMap { $0.isEmpty ? nil : $0 } ?? known?.title ?? ""
      pictures.append(
        DockWindowPicture(
          id: window.windowID, title: title, image: image, size: size, isMinimized: known?.isMinimized ?? false,
          element: known?.element))
    }
    return pictures
  }

  /// A window's shape fitted in the card, never larger than the window.
  static func cardSize(for window: CGSize) -> CGSize {
    guard window.width > 0, window.height > 0 else { return cardSize }
    let scale = min(cardSize.width / window.width, cardSize.height / window.height, 1)
    return CGSize(width: (window.width * scale).rounded(), height: (window.height * scale).rounded())
  }

  /// Brings the pictured window forward through Accessibility (by its window number, or
  /// its title), or else the app.
  static func raise(windowID: CGWindowID, title: String, pid: pid_t) {
    let windows = DockWindows.windows(of: pid)
    let match =
      windows.first { AccessibilityBridge.windowID(of: $0.element) == windowID }
      ?? windows.first { !title.isEmpty && $0.title == title }
    if let match {
      DockWindows.raise(match, pid: pid)
    } else {
      NSRunningApplication(processIdentifier: pid)?.activate()
    }
  }
}

/// The previews' window: above the dock, never key, so the front app keeps the keyboard.
final class DockPreviewPanel: NSPanel {
  static func make(content: some View) -> DockPreviewPanel {
    let host = FirstClickHostingView(rootView: AnyView(content))
    let panel = DockPreviewPanel(
      contentRect: CGRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.level = .popUpMenu
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .transient]
    panel.contentView = host
    return panel
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

/// A hosting view whose buttons answer the first click, in a window that is never key.
final class FirstClickHostingView: NSHostingView<AnyView> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The row of window pictures.
struct DockPreviewView: View {
  let pictures: [DockWindowPicture]
  let appIcon: NSImage
  let controls: [DockWindowAction]
  let onPick: (DockWindowPicture) -> Void
  let onAction: (DockWindowPicture, DockWindowAction) -> Void
  let onHover: (Bool) -> Void

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      ForEach(pictures) { picture in
        DockPreviewCard(
          picture: picture, appIcon: appIcon,
          controls: DockWindowAction.shown(controls, minimized: picture.isMinimized)
        ) {
          onPick(picture)
        } onAction: {
          onAction(picture, $0)
        }
      }
    }
    .padding(10)
    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    .onHover(perform: onHover)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("Window previews"))
  }
}

/// One window: its picture (or the app's icon), its title, and under the pointer the
/// close, minimise and full-screen buttons chosen, as on the window's own title bar.
private struct DockPreviewCard: View {
  let picture: DockWindowPicture
  let appIcon: NSImage
  let controls: [DockWindowAction]
  let action: () -> Void
  let onAction: (DockWindowAction) -> Void
  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      VStack(spacing: 6) {
        thumbnail
          .frame(width: picture.size.width, height: picture.size.height)
          .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        HStack(spacing: 3) {
          if picture.isMinimized { Image(systemName: "minus.circle").font(.caption2) }
          Text(verbatim: picture.title.isEmpty ? " " : picture.title).font(.caption).lineLimit(1)
        }
        .frame(maxWidth: picture.size.width)
      }
      .padding(6)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(isHovering ? 0.12 : 0))
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    // Before the overlay: its buttons keep their own names.
    .accessibilityLabel(Text(verbatim: picture.title.isEmpty ? "Window" : picture.title))
    .accessibilityAction(named: Text("Close")) { onAction(.close) }
    // Outside the card's button, so their clicks are their own.
    .overlay(alignment: .topLeading) {
      if isHovering, picture.element != nil, !controls.isEmpty { buttons.padding(11) }
    }
    .onHover { isHovering = $0 }
  }

  @ViewBuilder private var thumbnail: some View {
    if let image = picture.image {
      Image(decorative: image, scale: 2).resizable().scaledToFit()
    } else {
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(Color.primary.opacity(0.08))
        .overlay(Image(nsImage: appIcon).resizable().frame(width: 44, height: 44))
    }
  }

  private var buttons: some View {
    HStack(spacing: 6) {
      if controls.contains(.close) { control(.close, color: .red, symbol: "xmark", label: "Close") }
      if controls.contains(.minimize) { control(.minimize, color: .yellow, symbol: "minus", label: "Minimize") }
      if controls.contains(.fullScreen) {
        control(.fullScreen, color: .green, symbol: "arrow.up.left.and.arrow.down.right", label: "Full Screen")
      }
    }
  }

  private func control(_ kind: DockWindowAction, color: Color, symbol: String, label: LocalizedStringKey)
    -> some View
  {
    Button {
      onAction(kind)
    } label: {
      Circle()
        .fill(color)
        .frame(width: 14, height: 14)
        .overlay(Image(systemName: symbol).font(.system(size: 7, weight: .bold)).foregroundStyle(.black.opacity(0.6)))
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .help(Text(label))
    .accessibilityLabel(Text(label))
  }
}
