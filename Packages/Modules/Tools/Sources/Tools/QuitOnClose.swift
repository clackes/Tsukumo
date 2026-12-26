// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ApplicationServices
import ModuleKit
import Observation
import PrivateBridges

/// Quit on close (DESIGN.md §2.7, from the Vorssaint inventory): the chosen apps quit
/// when their last window closes, as on Windows. One Accessibility observer per running
/// app from the list, only while the list is not empty. The quit is a polite
/// `terminate()`, so unsaved documents still ask; a window in another Space keeps the
/// app open.
@MainActor
@Observable
final class QuitOnClose {
  enum Status: Equatable {
    case off
    case on
    case needsAccessibility
  }

  /// Bundle identifiers, in the order they were added.
  var apps: [String] = [] {
    didSet {
      guard apps != oldValue else { return }
      onChange?(apps)
      if isStarted { reconfigure() }
    }
  }
  private(set) var status = Status.off
  @ObservationIgnored var onChange: (([String]) -> Void)?
  @ObservationIgnored private let resources: ResourceBag
  @ObservationIgnored private var listeners: [ResourceBag.Token] = []
  @ObservationIgnored private var observers: [pid_t: AXObserver] = [:]
  @ObservationIgnored private var checks: [pid_t: Task<Void, Never>] = [:]
  @ObservationIgnored private var isStarted = false

  /// A closed window may be followed at once by another (a document replaced, a tab
  /// torn off): the windows are counted after this pause.
  static let settleDelay: Duration = .milliseconds(400)
  /// A busy app must not block the main thread.
  private static let timeout: Float = 0.25

  init(resources: ResourceBag) {
    self.resources = resources
  }

  /// No window here and none in another Space, while the app is the active one (the user
  /// just closed its window) and the session is unlocked: windows that vanish behind the
  /// lock screen or in a background app never quit it. `nil` (no answer) never quits.
  static func shouldQuit(windowsHere: Int?, windowsElsewhere: Int, isActive: Bool, isUnlocked: Bool) -> Bool {
    isActive && isUnlocked && windowsHere == 0 && windowsElsewhere == 0
  }

  func start() {
    isStarted = true
    reconfigure()
  }

  func stop() {
    isStarted = false
    teardown()
    status = .off
  }

  private func reconfigure() {
    teardown()
    guard isStarted, !apps.isEmpty else {
      status = .off
      return
    }
    guard AXIsProcessTrusted() else {
      status = .needsAccessibility
      // Accessibility may be granted from Settings: try again when Tsukumo comes back.
      listeners.append(
        resources.addObserver(NSApplication.didBecomeActiveNotification) { [weak self] in
          if AXIsProcessTrusted() { self?.reconfigure() }
        })
      return
    }
    status = .on
    let center = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
      listeners.append(resources.addObserver(name, center: center) { [weak self] in self?.sync() })
    }
    sync()
  }

  private func teardown() {
    for token in listeners { resources.cancel(token) }
    listeners = []
    for pid in Array(observers.keys) { detach(pid) }
    for check in checks.values { check.cancel() }
    checks = [:]
  }

  /// Watches the listed apps that run and forgets those that quit.
  private func sync() {
    let pids = Set(
      NSWorkspace.shared.runningApplications
        .filter { !$0.isTerminated && $0.bundleIdentifier.map(apps.contains) == true }
        .map(\.processIdentifier))
    for pid in Array(observers.keys) where !pids.contains(pid) { detach(pid) }
    for pid in pids where observers[pid] == nil { attach(pid) }
  }

  private func attach(_ pid: pid_t) {
    var created: AXObserver?
    guard AXObserverCreate(pid, Self.callback, &created) == .success, let observer = created else { return }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, Self.timeout)
    // Unretained: `teardown()` removes every observer before this object goes away.
    let refcon = Unmanaged.passUnretained(self).toOpaque()
    AXObserverAddNotification(observer, app, kAXWindowCreatedNotification as CFString, refcon)
    for window in Self.windows(of: app) ?? [] {
      AXObserverAddNotification(observer, window, kAXUIElementDestroyedNotification as CFString, refcon)
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    observers[pid] = observer
  }

  private func detach(_ pid: pid_t) {
    checks.removeValue(forKey: pid)?.cancel()
    guard let observer = observers.removeValue(forKey: pid) else { return }
    CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
  }

  /// A window opened (no quitting) or closed (count soon). A destroyed element may no
  /// longer tell its pid: then every watched app is counted, they are few.
  fileprivate func windowEvent(pid: pid_t, opened: Bool) {
    let pids = pid > 0 && observers[pid] != nil ? [pid] : Array(observers.keys)
    for pid in pids {
      checks.removeValue(forKey: pid)?.cancel()
      guard !opened else { continue }
      checks[pid] = Task { [weak self] in
        try? await Task.sleep(for: Self.settleDelay)
        guard !Task.isCancelled else { return }
        self?.quitIfWindowless(pid)
      }
    }
  }

  private func quitIfWindowless(_ pid: pid_t) {
    checks[pid] = nil
    guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
      let id = app.bundleIdentifier, apps.contains(id), app.isActive, Self.sessionIsUnlocked()
    else { return }
    let element = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(element, Self.timeout)
    let here = Self.windows(of: element)?.count
    let elsewhere = here == 0 ? Self.windowsInOtherSpaces(of: pid) : 0
    let quits = Self.shouldQuit(
      windowsHere: here, windowsElsewhere: elsewhere, isActive: app.isActive, isUnlocked: Self.sessionIsUnlocked())
    if quits { app.terminate() }
  }

  /// The user's session is on screen and not behind the lock screen.
  private static func sessionIsUnlocked() -> Bool {
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
    let onConsole = session[kCGSessionOnConsoleKey as String] as? Bool ?? false
    let locked = session["CGSSessionScreenIsLocked"] as? Bool ?? false
    return onConsole && !locked
  }

  /// Standard windows and dialogs in the current Space; `nil` if the app does not answer.
  private static func windows(of app: AXUIElement) -> [AXUIElement]? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
      let windows = value as? [AXUIElement]
    else { return nil }
    return windows.filter { window in
      var subrole: CFTypeRef?
      guard AXUIElementCopyAttributeValue(window, kAXSubroleAttribute as CFString, &subrole) == .success,
        let name = subrole as? String
      else { return false }
      return name == kAXStandardWindowSubrole || name == kAXDialogSubrole
    }
  }

  /// Windows the WindowServer knows for the app in every Space, confirmed through
  /// Accessibility: closed windows an app keeps in memory are not AX windows.
  private static func windowsInOtherSpaces(of pid: pid_t) -> Int {
    let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return 0 }
    let ids = Set(
      list.compactMap { info -> CGWindowID? in
        guard info[kCGWindowOwnerPID as String] as? pid_t == pid, info[kCGWindowLayer as String] as? Int == 0
        else { return nil }
        return info[kCGWindowNumber as String] as? CGWindowID
      })
    guard !ids.isEmpty else { return 0 }
    return AccessibilityBridge.remoteWindows(of: pid, wanted: ids).count
  }

  /// On the main run loop, where the observers' sources are. A new window gets its own
  /// "destroyed" notification here; only the pid and the kind cross into the main actor.
  private nonisolated static let callback: AXObserverCallback = { observer, element, notification, refcon in
    let opened = (notification as String) == kAXWindowCreatedNotification
    if opened {
      AXObserverAddNotification(observer, element, kAXUIElementDestroyedNotification as CFString, refcon)
    }
    var pid: pid_t = 0
    if AXUIElementGetPid(element, &pid) != .success { pid = 0 }
    let address = UInt(bitPattern: refcon)
    MainActor.assumeIsolated {
      guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
      Unmanaged<QuitOnClose>.fromOpaque(pointer).takeUnretainedValue().windowEvent(pid: pid, opened: opened)
    }
  }
}
