// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import ApplicationServices
import Darwin
import Foundation

/// The settings the running Dock takes without a restart.
public struct LiveDockState: Equatable, Sendable {
  public var autohide: Bool
  /// The icon size in points, as `tilesize` stores it (16–128; 1 is the hidden Dock's).
  public var tileSize: Double
  public var magnification: Bool
  public var launchAnimations: Bool
  /// "bottom", "left" or "right".
  public var orientation: String

  public init(autohide: Bool, tileSize: Double, magnification: Bool, launchAnimations: Bool, orientation: String) {
    self.autohide = autohide
    self.tileSize = tileSize
    self.magnification = magnification
    self.launchAnimations = launchAnimations
    self.orientation = orientation
  }

  /// What a Dock without preferences shows.
  public static let macOSDefaults = LiveDockState(
    autohide: false, tileSize: 48, magnification: false, launchAnimations: true, orientation: "bottom")

  var plist: [String: Any] {
    [
      "autohide": autohide, "tilesize": tileSize, "magnification": magnification, "launchanim": launchAnimations,
      "orientation": orientation,
    ]
  }

  init?(plist: [String: Any]?) {
    guard let plist, let autohide = plist["autohide"] as? Bool, let tileSize = plist["tilesize"] as? Double,
      let magnification = plist["magnification"] as? Bool, let launchAnimations = plist["launchanim"] as? Bool,
      let orientation = plist["orientation"] as? String
    else { return nil }
    self.init(
      autohide: autohide, tileSize: tileSize, magnification: magnification, launchAnimations: launchAnimations,
      orientation: orientation)
  }
}

/// The running Dock, behind a protocol so tests can count calls instead.
public protocol LiveDock: AnyObject {
  /// The running Dock's values; `nil` without CoreDock.
  func current() -> LiveDockState?
  /// Sends the values to the running Dock. Returns `false` without CoreDock.
  @discardableResult func apply(_ state: LiveDockState) -> Bool
  /// The windows minimised into the Dock now; `nil` when it cannot tell (no
  /// Accessibility, or windows minimised into their app's icon).
  func minimizedWindowCount() -> Int?
  /// When the running Dock process started; `nil` if there is none.
  func startDate() -> Date?
}

/// The real Dock: CoreDock (HIServices, private), what System Settings and System Events
/// use to change it live, plus Accessibility and libproc to look at it.
///
/// Checked on 22 Dec 2026 (macOS 27.0.1, no other dock app running, the Dock's process unchanged): auto-hide,
/// icon size, magnification, launch animations and the edge change at once. The reveal
/// delay (`autohide-delay`), the reveal speed (`autohide-time-modifier`) and `no-bouncing`
/// do not: the Dock reads them only when it starts, and `CoreDockSetPreferences` ignores
/// them. Showing the Dock again live also leaves `NSScreen.visibleFrame` without the
/// Dock's space until the Dock restarts.
public final class SystemLiveDock: LiveDock {
  private typealias GetBool = @convention(c) () -> DarwinBoolean
  private typealias SetBool = @convention(c) (DarwinBoolean) -> Void
  private typealias GetFloat = @convention(c) () -> Float
  private typealias SetFloat = @convention(c) (Float) -> Void
  private typealias GetEdge = @convention(c) (UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Void
  private typealias SetEdge = @convention(c) (Int32, Int32) -> Void

  private let handle = dlopen(
    "/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices", RTLD_LAZY)
  static let dockPath = "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock"

  public init() {}

  private func symbol<T>(_ name: String, as type: T.Type) -> T? {
    guard let handle, let pointer = dlsym(handle, name) else { return nil }
    return unsafeBitCast(pointer, to: type)
  }

  // CoreDock's edges: 1 top, 2 bottom, 3 left, 4 right.
  static func edgeNumber(_ orientation: String) -> Int32 {
    switch orientation {
    case "left": 3
    case "right": 4
    default: 2
    }
  }

  static func edgeName(_ number: Int32) -> String {
    switch number {
    case 3: "left"
    case 4: "right"
    default: "bottom"
    }
  }

  /// CoreDock's icon size runs from 0 (16 pt) to 1 (128 pt).
  static func coreDockTileSize(_ points: Double) -> Float { Float((points - 16) / 112) }
  static func points(_ coreDockTileSize: Float) -> Double { (Double(coreDockTileSize) * 112 + 16).rounded() }

  public func current() -> LiveDockState? {
    guard let autohide = symbol("CoreDockGetAutoHideEnabled", as: GetBool.self),
      let tileSize = symbol("CoreDockGetTileSize", as: GetFloat.self),
      let magnification = symbol("CoreDockIsMagnificationEnabled", as: GetBool.self),
      let launch = symbol("CoreDockIsLaunchAnimationsEnabled", as: GetBool.self),
      let edge = symbol("CoreDockGetOrientationAndPinning", as: GetEdge.self)
    else { return nil }
    var orientation: Int32 = 0
    var pinning: Int32 = 0
    edge(&orientation, &pinning)
    return LiveDockState(
      autohide: autohide().boolValue, tileSize: Self.points(tileSize()), magnification: magnification().boolValue,
      launchAnimations: launch().boolValue, orientation: Self.edgeName(orientation))
  }

  @discardableResult
  public func apply(_ state: LiveDockState) -> Bool {
    guard let autohide = symbol("CoreDockSetAutoHideEnabled", as: SetBool.self),
      let tileSize = symbol("CoreDockSetTileSize", as: SetFloat.self),
      let magnification = symbol("CoreDockSetMagnificationEnabled", as: SetBool.self),
      let launch = symbol("CoreDockSetLaunchAnimationsEnabled", as: SetBool.self),
      let getEdge = symbol("CoreDockGetOrientationAndPinning", as: GetEdge.self),
      let setEdge = symbol("CoreDockSetOrientationAndPinning", as: SetEdge.self)
    else { return false }
    // Hiding: out of sight first, then small. Showing: its size first, then in sight.
    if state.autohide { autohide(true) }
    var orientation: Int32 = 0
    var pinning: Int32 = 0
    getEdge(&orientation, &pinning)
    let edge = Self.edgeNumber(state.orientation)
    if edge != orientation { setEdge(edge, pinning) }
    tileSize(Self.coreDockTileSize(state.tileSize))
    magnification(DarwinBoolean(state.magnification))
    launch(DarwinBoolean(state.launchAnimations))
    if !state.autohide { autohide(false) }
    return true
  }

  public func minimizedWindowCount() -> Int? {
    let minimizesIntoApps = CFPreferencesCopyAppValue(
      "minimize-to-application" as CFString, "com.apple.dock" as CFString)
    guard AXIsProcessTrusted(), (minimizesIntoApps as? Bool) != true, let pid = Self.dockProcess()?.pid else {
      return nil
    }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.5)
    guard let list = Self.children(of: app).first(where: { Self.string($0, kAXRoleAttribute) == kAXListRole }) else {
      return nil
    }
    return Self.children(of: list).filter { Self.string($0, kAXSubroleAttribute) == "AXMinimizedWindowDockItem" }.count
  }

  public func startDate() -> Date? { Self.dockProcess()?.started }

  private static func children(of element: AXUIElement) -> [AXUIElement] {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else {
      return []
    }
    return value as? [AXUIElement] ?? []
  }

  private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
    return value as? String
  }

  /// The user's own Dock process (libproc: no AppKit in the guard).
  static func dockProcess() -> (pid: pid_t, started: Date)? {
    let count = proc_listallpids(nil, 0)
    guard count > 0 else { return nil }
    var pids = [pid_t](repeating: 0, count: Int(count) + 32)
    let filled = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
    guard filled > 0 else { return nil }
    let uid = getuid()
    let wantedName = Array("Dock".utf8)
    let wantedPath = Array(dockPath.utf8)
    var path = [UInt8](repeating: 0, count: 4096)
    for pid in pids.prefix(Int(filled)) where pid > 0 {
      var info = proc_bsdinfo()
      let size = Int32(MemoryLayout<proc_bsdinfo>.size)
      guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_uid == uid else { continue }
      let name = withUnsafeBytes(of: info.pbi_comm) { Array($0.prefix { $0 != 0 }) }
      guard name == wantedName else { continue }
      let length = path.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
      guard length > 0, Array(path.prefix(Int(length))) == wantedPath else { continue }
      let started = Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
      return (pid, Date(timeIntervalSince1970: started))
    }
    return nil
  }
}
