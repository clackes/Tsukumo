// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ApplicationServices
import ModuleKit

/// A window minimised into Apple's hidden Dock, as Tsukumo's dock shows it (phase 4).
struct MinimizedWindow: Equatable, Sendable {
  /// Its place among the minimised windows: the tile's identity.
  let id: String
  let title: String
  /// The app it belongs to, when Tsukumo could tell.
  let bundleID: String?
}

/// One item of Apple's Dock, as read through Accessibility.
struct SystemDockEntry: Equatable, Sendable {
  enum Kind: Equatable, Sendable { case app, minimizedWindow, other }

  var kind: Kind
  var title: String
  var url: URL?
  var statusLabel: String?
}

/// What Tsukumo reads from Apple's Dock, which keeps running hidden (spikes D2 and D3,
/// SPIKES.md 32–33): the badge of each app (`AXStatusLabel`) and the minimised windows
/// (`AXMinimizedWindowDockItem`). Pure, so it can be tested.
enum SystemDockItems {
  static let bundleID = "com.apple.dock"

  static func kind(subrole: String?) -> SystemDockEntry.Kind {
    switch subrole {
    case "AXApplicationDockItem": .app
    case "AXMinimizedWindowDockItem": .minimizedWindow
    default: .other
    }
  }

  /// Badges by bundle identifier. An item without a URL is matched to a running app by
  /// its name (`bundleIDByName`).
  static func badges(
    _ entries: [SystemDockEntry], bundleIDAt: (URL) -> String?, bundleIDByName: [String: String]
  ) -> [String: String] {
    var badges: [String: String] = [:]
    for entry in entries where entry.kind == .app {
      guard let label = label(entry.statusLabel),
        let bundleID = bundleID(of: entry, bundleIDAt: bundleIDAt, bundleIDByName: bundleIDByName)
      else { continue }
      badges[bundleID] = label
    }
    return badges
  }

  /// The app an item stands for: by its URL, else by a running app's name.
  static func bundleID(
    of entry: SystemDockEntry, bundleIDAt: (URL) -> String?, bundleIDByName: [String: String]
  ) -> String? {
    entry.url.flatMap(bundleIDAt) ?? bundleIDByName[entry.title]
  }

  /// A badge worth showing: not missing, not blank.
  static func label(_ statusLabel: String?) -> String? {
    guard let label = statusLabel?.trimmingCharacters(in: .whitespaces), !label.isEmpty else { return nil }
    return label
  }

  /// The apps whose every window is minimised: they own one of the Dock's minimised
  /// windows and `hasOpenWindow` finds no other. Windows on another desktop are not
  /// seen by Accessibility, so such an app counts as all minimised.
  static func allMinimized(_ windows: [MinimizedWindow], hasOpenWindow: (String) -> Bool) -> Set<String> {
    Set(windows.compactMap(\.bundleID)).filter { !hasOpenWindow($0) }
  }

  /// The minimised windows in the Dock's order. `owners` lists, for each title, the
  /// apps with a minimised window of that title; each match uses one up, so two
  /// windows with the same title go to their two apps.
  static func minimized(_ entries: [SystemDockEntry], owners: [String: [String]]) -> [MinimizedWindow] {
    var owners = owners
    return entries.filter { $0.kind == .minimizedWindow }.enumerated().map { index, entry in
      var bundleID: String?
      if var apps = owners[entry.title], !apps.isEmpty {
        bundleID = apps.removeFirst()
        owners[entry.title] = apps
      }
      return MinimizedWindow(id: "window:\(index)", title: entry.title, bundleID: bundleID)
    }
  }
}

/// Reads Apple's hidden Dock through Accessibility. Its list posts AXCreated and
/// AXUIElementDestroyed when icons come and go, and nothing else (the spike of
/// DESIGN.md §2.2.2), so it is read in full again after those, after apps launch, quit
/// or come to the front, the pointer enters the bar, unlock and wake. A badge changing
/// in an app left in the background says nothing to anyone (checked on 22 Dec 2026: no
/// AX, distributed or LaunchServices notification), so while badges are shown their
/// labels alone are read every 3 s, except while the screens sleep or are locked.
@MainActor
final class SystemDockReader {
  private(set) var badges: [String: String] = [:]
  private(set) var minimized: [MinimizedWindow] = []
  /// The apps with every window minimised, read only while `tracksMinimizedApps`.
  private(set) var minimizedApps: Set<String> = []
  var onChange: (() -> Void)?
  /// The dock marks apps with every window minimised: their windows are read too.
  var tracksMinimizedApps = false {
    didSet { if tracksMinimizedApps != oldValue { refreshSoon() } }
  }
  /// Badges are shown: their labels are read on a timer too.
  var pollsBadges = false {
    didSet { updateBadgeTimer() }
  }

  private var pid: pid_t = 0
  private var list: AXUIElement?
  private var observer: AXObserver?
  private var pending: Task<Void, Never>?
  private var reading: Task<Void, Never>?
  /// How to bring each minimised window back: the app's own window when it was
  /// matched, else the Dock's item.
  private var restorers: [String: @MainActor () -> Void] = [:]
  /// The minimised windows' titles read last: the apps' windows are read again only
  /// when they change.
  private var windowTitles: [String] = []
  /// The apps' items read last, to read their badges alone.
  private var badgeItems: [(element: AXUIElement, bundleID: String)] = []
  private var badgeTimer: ResourceBag.Token?
  private weak var resources: ResourceBag?
  /// The screens are on and the session unlocked: nobody sees badges otherwise.
  private var isAwake = true
  /// A busy Dock or app must not hold the main thread for long.
  private static let timeout: Float = 0.25
  static let badgeInterval = Duration.seconds(3)

  func start(resources: ResourceBag) {
    self.resources = resources
    let workspace = NSWorkspace.shared.notificationCenter
    let events = [
      NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
      NSWorkspace.didActivateApplicationNotification,
    ]
    for name in events {
      resources.addObserver(name, center: workspace) { [weak self] in self?.refreshSoon() }
    }
    let distributed = DistributedNotificationCenter.default()
    for (name, awake) in [
      (NSWorkspace.screensDidWakeNotification, true), (NSWorkspace.sessionDidBecomeActiveNotification, true),
      (NSWorkspace.screensDidSleepNotification, false), (NSWorkspace.sessionDidResignActiveNotification, false),
    ] {
      resources.addObserver(name, center: workspace) { [weak self] in self?.setAwake(awake) }
    }
    for (name, awake) in [("com.apple.screenIsUnlocked", true), ("com.apple.screenIsLocked", false)] {
      resources.addObserver(Notification.Name(name), center: distributed) { [weak self] in self?.setAwake(awake) }
    }
    resources.add(.observer) { [weak self] in self?.stop() }
    refresh()
    updateBadgeTimer()
  }

  private func setAwake(_ awake: Bool) {
    isAwake = awake
    updateBadgeTimer()
    if awake { refreshSoon() }
  }

  private func updateBadgeTimer() {
    let wanted = pollsBadges && isAwake && resources != nil
    guard wanted != (badgeTimer != nil) else { return }
    if let badgeTimer { resources?.cancel(badgeTimer) }
    badgeTimer = nil
    guard wanted, let resources else { return }
    badgeTimer = resources.addTimer(every: Self.badgeInterval, tolerance: .seconds(1)) { [weak self] in
      self?.refreshBadges()
    }
  }

  /// The badges alone, from the apps' items read last; a gone item (a new Dock
  /// process) means a full read.
  private func refreshBadges() {
    guard reading == nil else { return }
    let items = SystemDockScan.BadgeItems(items: badgeItems)
    reading = Task { [weak self] in
      let labels = await SystemDockScan.labels(of: items)
      guard let self, !Task.isCancelled else { return }
      self.reading = nil
      guard let labels else { return self.refresh() }
      guard labels != self.badges else { return }
      self.badges = labels
      self.onChange?()
    }
  }

  func stop() {
    pending?.cancel()
    pending = nil
    reading?.cancel()
    reading = nil
    if let badgeTimer { resources?.cancel(badgeTimer) }
    badgeTimer = nil
    badgeItems = []
    detach()
    restorers = [:]
    windowTitles = []
  }

  /// Reads the Dock soon, then again once its own animation is over.
  func refreshSoon() {
    pending?.cancel()
    pending = Task { [weak self] in
      for delay in [150, 600] {
        try? await Task.sleep(for: .milliseconds(delay))
        guard !Task.isCancelled else { return }
        self?.refresh()
      }
    }
  }

  /// The Dock and the apps answer in their own time, dozens of questions for each read:
  /// asked from the main thread they stopped the bar just as the pointer came in.
  func refresh() {
    guard let list = dockList() else { return apply(SystemDockScan()) }
    let request = SystemDockScan.Request(
      list: list, titles: windowTitles, lacksOwners: minimized.contains { $0.bundleID == nil }, minimized: minimized,
      tracksMinimizedApps: tracksMinimizedApps, timeout: Self.timeout)
    reading?.cancel()
    reading = Task { [weak self] in
      let scan = await SystemDockScan.read(request)
      guard let self, !Task.isCancelled else { return }
      self.reading = nil
      self.apply(scan)
    }
  }

  private func apply(_ scan: SystemDockScan) {
    badgeItems = scan.badgeItems
    windowTitles = scan.windowTitles
    if let owned = scan.owned {
      restorers = Self.restorers(for: scan.minimized, items: scan.windowItems, owned: owned)
    }
    guard scan.badges != badges || scan.minimized != minimized || scan.minimizedApps != minimizedApps else { return }
    badges = scan.badges
    minimized = scan.minimized
    minimizedApps = scan.minimizedApps
    onChange?()
  }

  /// Brings a minimised window back, as a click on it in Apple's Dock would.
  func restore(_ id: String) {
    restorers[id]?()
    refreshSoon()
  }

  // MARK: Reading

  /// The list of Apple's Dock, found again when the Dock is a new process.
  private func dockList() -> AXUIElement? {
    guard AXIsProcessTrusted(),
      let dock = NSRunningApplication.runningApplications(withBundleIdentifier: SystemDockItems.bundleID).first
    else {
      detach()
      return nil
    }
    if dock.processIdentifier != pid || list == nil { attach(to: dock.processIdentifier) }
    return list
  }

  private static func restorers(
    for windows: [MinimizedWindow], items: [AXUIElement], owned: [SystemDockScan.OwnedWindow]
  ) -> [String: @MainActor () -> Void] {
    var unused = owned
    var result: [String: @MainActor () -> Void] = [:]
    for (window, item) in zip(windows, items) {
      if let index = unused.firstIndex(where: { $0.title == window.title && $0.bundleID == window.bundleID }) {
        let match = unused.remove(at: index)
        result[window.id] = { DockWindows.raise(match.window, pid: match.pid) }
      } else {
        result[window.id] = { AXUIElementPerformAction(item, kAXPressAction as CFString) }
      }
    }
    return result
  }

  // MARK: Observing

  private func attach(to pid: pid_t) {
    detach()
    self.pid = pid
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, Self.timeout)
    guard let children: [AXUIElement] = SystemDockScan.attribute(app, kAXChildrenAttribute),
      let list = children.first(where: { SystemDockScan.attribute($0, kAXRoleAttribute) == kAXListRole })
    else { return }
    self.list = list
    var observer: AXObserver?
    guard AXObserverCreate(pid, Self.callback, &observer) == .success, let observer else { return }
    // Unretained: `stop()` removes the observer before this object goes away.
    let refcon = Unmanaged.passUnretained(self).toOpaque()
    for name in [kAXCreatedNotification, kAXUIElementDestroyedNotification] {
      AXObserverAddNotification(observer, list, name as CFString, refcon)
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    self.observer = observer
  }

  private func detach() {
    if let observer {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }
    observer = nil
    list = nil
    pid = 0
  }

  /// Called on the main run loop, where the observer's source is. The pointer crosses
  /// into the main actor as a plain address.
  private nonisolated static let callback: AXObserverCallback = { _, _, _, refcon in
    let address = UInt(bitPattern: refcon)
    MainActor.assumeIsolated {
      guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
      Unmanaged<SystemDockReader>.fromOpaque(pointer).takeUnretainedValue().refreshSoon()
    }
  }
}
