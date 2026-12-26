// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// Which widgets of the shared catalog go in the dock, and how wide (DESIGN.md
/// §2.2.3, phase 2). A dock widget is one tile tall, so only one-row sizes count.
enum DockWidgets {
  /// The camera mirror would keep the camera on for as long as the dock is on screen;
  /// the Apps widget would repeat the dock's own apps; the dock never takes the keyboard,
  /// so there is no typing to Claude; the sessions are read when an island opens, and in
  /// a dock that is always there they would grow old.
  static let excluded: Set<String> = [
    "islands.mirror", FavoriteAppsWidget.id, "islands.claudechat", "islands.claudesessions",
  ]
  static let maximumColumns = 3

  /// The widths, in icons, a widget can take in the dock.
  static func columnsAllowed(_ sizes: [WidgetSize]) -> [Int] {
    Array(Set(sizes.filter { $0.rows == 1 && $0.columns <= maximumColumns }.map(\.columns))).sorted()
  }

  static func canShow(_ descriptor: WidgetDescriptor) -> Bool {
    !excluded.contains(descriptor.id) && !columnsAllowed(descriptor.sizes).isEmpty
  }

  /// The width a widget is drawn at: the saved one when allowed, else the nearest
  /// smaller one, else the smallest. Along a side edge a tile is one icon wide, so
  /// only widgets with a 1×1 size are shown there.
  static func columns(saved: Int, allowed: [Int], edge: DockEdge) -> Int? {
    guard !allowed.isEmpty else { return nil }
    if edge != .bottom { return allowed.contains(1) ? 1 : nil }
    if allowed.contains(saved) { return saved }
    return allowed.last { $0 <= saved } ?? allowed.first
  }

  /// The size a widget's view is built at: the islands' grid cell, scaled down to the
  /// tile when drawn.
  static func baseSize(columns: Int) -> CGSize {
    WidgetMetrics.frame(WidgetSize(columns: columns, rows: 1))
  }
}

extension DockWidgetClick {
  var title: LocalizedStringKey {
    switch self {
    case .showDetail: "Show the details"
    case .openApp: "Open the app"
    case .nothing: "Nothing"
    }
  }
}

extension DockClickAction {
  var title: LocalizedStringKey {
    switch self {
    case .bringForward: "Bring forward"
    case .hide: "Hide"
    case .minimize: "Minimize"
    case .hideOthers: "Hide the others"
    case .showAllWindows: "Show all windows"
    case .showInFinder: "Show in Finder"
    case .quit: "Quit"
    case .nothing: "Nothing"
    }
  }
}

/// The scale a widget is drawn at, set by the bar at every frame of the magnification.
@MainActor
@Observable
final class DockWidgetScale {
  var value: CGFloat = 1
}

/// A widget at its catalog size, scaled to its tile and centred in it. Always on
/// screen, so it takes data at the module's resting pace (`.ambient`).
struct DockWidgetContent: View {
  let scale: DockWidgetScale
  let base: CGSize
  let content: AnyView
  let backgroundOpacity: Double
  let accent: Color?
  var showsLevels = false
  /// The tiles' corners at the catalog's size; nil for the widgets' own.
  var cornerRadius: CGFloat?
  /// Now Playing in DockFix's Glass style.
  var glass = false
  var musicApp = MusicApp.automatic
  var clockStyle = DockClockStyle()
  var scrollsTitles = true
  var showsProgress = true

  var body: some View {
    content
      .frame(width: base.width, height: base.height)
      .environment(\.widgetCornerRadius, cornerRadius ?? WidgetMetrics.radius)
      .environment(\.widgetPresentation, .ambient)
      .environment(\.widgetBackgroundOpacity, backgroundOpacity)
      .environment(\.widgetAccent, accent)
      .environment(\.nowPlayingShowsLevels, showsLevels)
      .environment(\.nowPlayingGlass, glass)
      .environment(\.preferredMusicApp, musicApp)
      .environment(\.dockClockStyle, clockStyle)
      .environment(\.nowPlayingScrollsTitles, scrollsTitles)
      .environment(\.nowPlayingShowsProgress, showsProgress)
      .scaleEffect(scale.value, anchor: .topLeading)
      .frame(width: base.width * scale.value, height: base.height * scale.value, alignment: .topLeading)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

/// A widget's detail over its tile: the month a clock or a date asks for, in the
/// islands' dark look (DockFix's calendar popover is 346×474 pt, with larger type).
/// Opaque: at 90% the windows below showed through the month (23 Dec 2026).
struct DockWidgetDetail: View {
  let content: AnyView
  static let size = CGSize(width: 240, height: 340)

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    content
      .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
      .padding(14)
      .background(.black, in: shape)
      .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
      .environment(\.colorScheme, .dark)
  }
}

/// The hosting view of one widget tile. It takes the first click, since the dock's
/// panel never becomes key, and shows the tile's menu on a right click.
final class DockWidgetHost: NSHostingView<DockWidgetContent> {
  var menuProvider: (@MainActor () -> NSMenu?)?
  var columns = 1
  /// The click action the widget was built with.
  var click = DockWidgetClick.showDetail

  required init(rootView: DockWidgetContent) {
    super.init(rootView: rootView)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func menu(for event: NSEvent) -> NSMenu? {
    menuProvider?()
  }

  /// VoiceOver's "show menu" (and the agent's probe): the same menu at the widget.
  override func accessibilityPerformShowMenu() -> Bool {
    guard let menu = menuProvider?() else { return false }
    // After the Accessibility call has returned: the menu runs its own tracking loop.
    Task { @MainActor [weak self] in
      guard let self else { return }
      menu.popUp(positioning: nil, at: NSPoint(x: self.bounds.midX, y: self.bounds.maxY + 4), in: self)
    }
    return true
  }
}

// MARK: Dragging a widget (phase 3)

/// A press on a widget, watched from the dock's window.
struct WidgetPress {
  let tileID: String
  /// Where it began, in the bar's coordinates.
  let start: CGPoint
  /// It moved far enough: the bar drags the widget and its controls no longer see it.
  var isDragging = false
}

extension DockBarView {
  /// The dock window's mouse events before its views get them; true when used up here.
  /// A press on a widget belongs to its controls until it moves a few points; then it
  /// drags the widget along the bar like an app tile. It cannot wait for the hosting
  /// view's `mouseDragged`: SwiftUI's gesture recognizers take a moving press away.
  func routeWindowEvent(_ event: NSEvent) -> Bool {
    switch event.type {
    case .leftMouseDown:
      let point = convert(event.locationInWindow, from: nil)
      widgetPress = widgetHosts.first { !$0.value.isHidden && $0.value.superview?.frame.contains(point) == true }
        .map { WidgetPress(tileID: $0.key, start: point) }
      return false
    case .leftMouseDragged:
      guard var press = widgetPress else { return false }
      if !press.isDragging {
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - press.start.x, point.y - press.start.y) > 4 else { return false }
        // First: the release that ends the press climbs the responder chain to this
        // view's mouseUp, which would drop a drag armed before it.
        (window as? DockPanel)?.cancelPress(like: event)
        guard beginDrag(tileID: press.tileID, at: press.start) else {
          widgetPress = nil
          return true
        }
        press.isDragging = true
        widgetPress = press
      }
      mouseDragged(with: event)
      return true
    case .leftMouseUp:
      guard let press = widgetPress else { return false }
      widgetPress = nil
      guard press.isDragging else { return false }
      mouseUp(with: event)
      return true
    default:
      return false
    }
  }
}
