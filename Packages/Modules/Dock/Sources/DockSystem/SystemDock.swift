// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Apple's Dock preferences, behind a protocol so tests can use a dictionary.
public protocol DockPreferences: AnyObject {
  func value(_ key: String) -> Any?
  func set(_ key: String, _ value: Any?)
  func synchronize()
}

/// The real `com.apple.dock` domain, through CFPreferences.
public final class SystemDockPreferences: DockPreferences {
  private let domain = "com.apple.dock" as CFString

  public init() {}

  public func value(_ key: String) -> Any? {
    CFPreferencesCopyAppValue(key as CFString, domain)
  }

  public func set(_ key: String, _ value: Any?) {
    CFPreferencesSetAppValue(key as CFString, value.map { $0 as AnyObject }, domain)
  }

  public func synchronize() {
    CFPreferencesAppSynchronize(domain)
  }
}

/// Hides Apple's Dock with its own preferences and gives it back exactly as it was
/// (DESIGN.md §2.2.3, spike D0). Before the first change the user's values go to a
/// journal, with the list of keys that did not exist, so the restore deletes them
/// instead of writing a default. The journal is the only state: while it exists,
/// Apple's Dock is ours to give back, also after a crash.
///
/// The Dock reads some of these preferences only when it starts, but every restart
/// puts the windows minimised into it back on screen. So the Dock restarts only while
/// no window is minimised; otherwise the values it takes live are sent through
/// CoreDock (`LiveDock`) and the rest waits for the next restart, which
/// `completeHide()` does once the last minimised window is back.
public final class SystemDock {
  /// Every key Tsukumo may write.
  public static let managedKeys = [
    "autohide", "autohide-delay", "autohide-time-modifier", "tilesize", "magnification", "launchanim",
    "no-bouncing", "orientation",
  ]
  /// A reveal delay this long means some dock replacement hides Apple's Dock.
  static let replacedDelay = 60.0
  /// The hidden Dock's icon size (`tilesize`).
  static let hiddenTileSize = 1.0

  private let preferences: DockPreferences
  public let journalURL: URL
  private let live: LiveDock?
  private let restartDock: () -> Void
  /// Hidden live: the running Dock still has the user's reveal delay, so it can peek
  /// out at its edge (behind Tsukumo's dock) until it restarts.
  public private(set) var awaitsRestart = false

  public init(
    preferences: DockPreferences = SystemDockPreferences(),
    journalURL: URL = SystemDock.defaultJournalURL,
    live: LiveDock? = SystemLiveDock(),
    restartDock: @escaping () -> Void = SystemDock.killDock
  ) {
    self.preferences = preferences
    self.journalURL = journalURL
    self.live = live
    self.restartDock = restartDock
  }

  /// How `hide` dealt with the running Dock.
  public enum HideOutcome: Equatable, Sendable {
    /// The preferences already hid it: nothing was sent.
    case unchanged
    /// It restarted with the new preferences.
    case restarted
    /// It took what it can live; the rest waits for its next restart.
    case live
  }

  /// `Application Support/Tsukumo/Dock/system-dock.plist`.
  public static var defaultJournalURL: URL {
    let support =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
    return support.appendingPathComponent("Tsukumo/Dock/system-dock.plist")
  }

  /// `true` while Tsukumo holds Apple's Dock hidden (the journal exists).
  public var isHidden: Bool { FileManager.default.fileExists(atPath: journalURL.path) }

  /// Apple's Dock is hidden by someone, us or another dock replacement.
  public var looksReplaced: Bool {
    preferences.synchronize()
    let autohide = (preferences.value("autohide") as? NSNumber)?.boolValue ?? false
    let delay = (preferences.value("autohide-delay") as? NSNumber)?.doubleValue ?? 0
    return autohide && delay >= Self.replacedDelay
  }

  /// The values that keep Apple's Dock out of sight. `slowReveal` stretches its arrival
  /// to a minute, for full-screen apps, where macOS ignores the reveal delay. The hidden
  /// Dock sits on `orientation` ("bottom", "left" or "right"), the edge of Tsukumo's dock,
  /// so minimised windows fly toward the dock the user sees.
  static func hiddenValues(slowReveal: Bool, orientation: String, journal: Journal) -> [String: Any?] {
    var values: [String: Any?] = [
      "autohide": true, "autohide-delay": 1000.0, "tilesize": hiddenTileSize, "magnification": false,
      "launchanim": false, "no-bouncing": true, "orientation": orientation,
    ]
    // `updateValue` keeps a nil: the key is then deleted, not skipped.
    values.updateValue(slowReveal ? 60.0 : journal.values["autohide-time-modifier"], forKey: "autohide-time-modifier")
    return values
  }

  /// The hidden Dock's live values.
  static func hiddenLiveState(orientation: String) -> LiveDockState {
    LiveDockState(
      autohide: true, tileSize: hiddenTileSize, magnification: false, launchAnimations: false,
      orientation: orientation)
  }

  /// The user's live values: the journal's, else what the Dock showed when it was
  /// saved, else macOS's defaults.
  static func restoredLiveState(journal: Journal) -> LiveDockState {
    let shown = journal.live ?? .macOSDefaults
    let values = journal.values
    return LiveDockState(
      autohide: (values["autohide"] as? NSNumber)?.boolValue ?? shown.autohide,
      tileSize: (values["tilesize"] as? NSNumber)?.doubleValue ?? shown.tileSize,
      magnification: (values["magnification"] as? NSNumber)?.boolValue ?? shown.magnification,
      launchAnimations: (values["launchanim"] as? NSNumber)?.boolValue ?? shown.launchAnimations,
      orientation: values["orientation"] as? String ?? shown.orientation)
  }

  /// A restart costs nothing while no window is minimised into the Dock.
  static func restartsToHide(minimizedWindows: Int?) -> Bool { minimizedWindows == 0 }

  /// Giving the Dock back restarts it while no window is minimised, and also when the
  /// running Dock started with the hidden values and the user auto-hides it: its
  /// 1000 s reveal delay would keep it out of sight for good.
  static func restartsToRestore(minimizedWindows: Int?, userAutohide: Bool, dockStarted: Date?, hiddenSince: Date?)
    -> Bool
  {
    if minimizedWindows == 0 { return true }
    guard userAutohide, let dockStarted, let hiddenSince else { return false }
    return dockStarted > hiddenSince
  }

  /// Hides Apple's Dock. Nothing is sent to it unless a value changed.
  @discardableResult
  public func hide(slowReveal: Bool, orientation: String = "bottom") throws -> HideOutcome {
    let journal = try currentJournal() ?? saveJournal()
    preferences.synchronize()
    var changed = false
    for (key, value) in Self.hiddenValues(slowReveal: slowReveal, orientation: orientation, journal: journal) {
      guard !Self.same(preferences.value(key), value) else { continue }
      preferences.set(key, value)
      changed = true
    }
    guard changed else { return .unchanged }
    preferences.synchronize()
    if let live, !Self.restartsToHide(minimizedWindows: live.minimizedWindowCount()),
      live.apply(Self.hiddenLiveState(orientation: orientation))
    {
      awaitsRestart = true
      return .live
    }
    restartDock()
    awaitsRestart = false
    return .restarted
  }

  /// Restarts the Dock hidden live, now that no window is minimised into it.
  /// - Returns: `true` if it restarted.
  @discardableResult
  public func completeHide() -> Bool {
    guard awaitsRestart, isHidden, live?.minimizedWindowCount() == 0 else { return false }
    restartDock()
    awaitsRestart = false
    return true
  }

  /// Gives Apple's Dock back from the journal and deletes it.
  /// - Returns: `false` if there was nothing to give back.
  @discardableResult
  public func restore() -> Bool {
    guard let journal = try? currentJournal() else { return false }
    let state = Self.restoredLiveState(journal: journal)
    let restarts =
      live.map {
        Self.restartsToRestore(
          minimizedWindows: $0.minimizedWindowCount(), userAutohide: state.autohide, dockStarted: $0.startDate(),
          hiddenSince: journal.saved)
      } ?? true
    // Live, the Dock writes some of the values it receives into its preferences a moment
    // later: the journal's values go in after that.
    let appliedLive = !restarts && live?.apply(state) == true
    if appliedLive { usleep(300_000) }
    for (key, value) in journal.values { preferences.set(key, value) }
    for key in journal.absent { preferences.set(key, nil) }
    preferences.synchronize()
    if !appliedLive { restartDock() }
    awaitsRestart = false
    try? FileManager.default.removeItem(at: journalURL)
    return true
  }

  // MARK: Journal

  public struct Journal: Equatable {
    public var values: [String: Any]
    public var absent: [String]
    /// What the running Dock showed before it was hidden, for a live restore of the
    /// keys that were absent. `nil` when another app had hidden it.
    public var live: LiveDockState?
    public var saved: Date?

    public static func == (lhs: Journal, rhs: Journal) -> Bool {
      lhs.absent.sorted() == rhs.absent.sorted()
        && NSDictionary(dictionary: lhs.values).isEqual(to: rhs.values) && lhs.live == rhs.live
    }
  }

  func currentJournal() throws -> Journal? {
    guard let data = try? Data(contentsOf: journalURL) else { return nil }
    guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
      return nil
    }
    return Journal(
      values: plist["values"] as? [String: Any] ?? [:], absent: plist["absent"] as? [String] ?? [],
      live: LiveDockState(plist: plist["live"] as? [String: Any]), saved: plist["saved"] as? Date)
  }

  /// Records the user's values. If another dock replacement already hides Apple's Dock,
  /// its values are not the user's: the journal then gives back macOS's defaults.
  private func saveJournal() throws -> Journal {
    preferences.synchronize()
    let foreign = looksReplaced
    var journal = Journal(values: [:], absent: [], live: foreign ? nil : live?.current(), saved: Date())
    for key in Self.managedKeys {
      if !foreign, let value = preferences.value(key) {
        journal.values[key] = value
      } else {
        journal.absent.append(key)
      }
    }
    var plist: [String: Any] = ["values": journal.values, "absent": journal.absent, "saved": journal.saved ?? Date()]
    if let shown = journal.live { plist["live"] = shown.plist }
    let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    try FileManager.default.createDirectory(
      at: journalURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: journalURL, options: .atomic)
    return journal
  }

  static func same(_ lhs: Any?, _ rhs: Any?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil): true
    case (let left?, let right?): (left as AnyObject).isEqual(right)
    default: false
    }
  }

  // MARK: Restart and guard

  /// `killall Dock`: launchd starts it again with the new preferences.
  public static func killDock() {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
    process.arguments = ["Dock"]
    try? process.run()
    process.waitUntilExit()
  }

  /// Waits for `pid` to exit (kqueue, no polling), then gives Apple's Dock back if
  /// the journal is still there: the app crashed or was killed. Never returns.
  public static func guardDock(watching pid: pid_t, journalURL: URL) -> Never {
    let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
    source.setEventHandler {
      SystemDock(journalURL: journalURL).restore()
      exit(0)
    }
    source.resume()
    // The app may already be gone before the source was armed.
    if kill(pid, 0) != 0 {
      SystemDock(journalURL: journalURL).restore()
      exit(0)
    }
    dispatchMain()
  }
}
