// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Dock
@testable import DockSystem

/// The running Dock, without CoreDock: records what it was sent.
final class FakeLiveDock: LiveDock {
  var shown: LiveDockState?
  var minimized: Int?
  var started: Date?
  var applied: [LiveDockState] = []

  init(shown: LiveDockState?, minimized: Int?, started: Date? = nil) {
    self.shown = shown
    self.minimized = minimized
    self.started = started
  }

  func current() -> LiveDockState? { shown }

  func apply(_ state: LiveDockState) -> Bool {
    applied.append(state)
    shown = state
    return true
  }

  func minimizedWindowCount() -> Int? { minimized }
  func startDate() -> Date? { started }
}

/// Hiding and giving back Apple's Dock, on a dictionary instead of `com.apple.dock`
/// and with a counter instead of `killall Dock` (spike D0, SPIKES.md 30).
@Suite("System Dock journal")
struct SystemDockTests {
  /// The maintainer's real values, as DockFix's journal recorded them on 21 Dec 2026.
  private func userPreferences() -> FakeDockPreferences {
    let preferences = FakeDockPreferences()
    preferences.values = [
      "autohide": false, "tilesize": 44.0, "magnification": true, "largesize": 75.0, "show-recents": false,
    ]
    return preferences
  }

  /// What the maintainer's Dock showed before Tsukumo hid it.
  private let userShown = LiveDockState(
    autohide: false, tileSize: 44, magnification: true, launchAnimations: true, orientation: "bottom")

  private func journalURL() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("tsukumo-dock-\(UUID().uuidString)/journal.plist")
  }

  @Test("hide, then restore: the user's values come back and absent keys are deleted")
  func roundTrip() throws {
    let preferences = userPreferences()
    let before = NSDictionary(dictionary: preferences.values)
    var restarts = 0
    let live = FakeLiveDock(shown: userShown, minimized: 0)
    let dock = SystemDock(preferences: preferences, journalURL: journalURL(), live: live) { restarts += 1 }
    #expect(!dock.isHidden)
    #expect(try dock.hide(slowReveal: false, orientation: "left") == .restarted)
    #expect(!dock.awaitsRestart)
    #expect(live.applied.isEmpty)
    #expect(dock.isHidden)
    #expect(dock.looksReplaced)
    #expect(preferences.values["tilesize"] as? Double == 1)
    #expect(preferences.values["orientation"] as? String == "left")
    #expect(preferences.values["autohide-delay"] as? Double == 1000)
    #expect(restarts == 1)
    // Nothing changed: no second restart of the Dock.
    #expect(try dock.hide(slowReveal: false, orientation: "left") == .unchanged)
    #expect(restarts == 1)
    #expect(dock.restore())
    #expect(!dock.isHidden)
    #expect(restarts == 2)
    #expect(live.applied.isEmpty)
    #expect(NSDictionary(dictionary: preferences.values) == before)
    #expect(!dock.restore())
  }

  @Test("hiding again keeps the first journal, so the user's values are never lost")
  func secondHide() throws {
    let preferences = userPreferences()
    let url = journalURL()
    let dock = SystemDock(preferences: preferences, journalURL: url, live: nil) {}
    try dock.hide(slowReveal: false)
    try dock.hide(slowReveal: true, orientation: "right")
    #expect(preferences.values["autohide-time-modifier"] as? Double == 60)
    // Turning the full-screen option off takes the slow reveal away again.
    try dock.hide(slowReveal: false, orientation: "right")
    #expect(preferences.values["autohide-time-modifier"] == nil)
    try dock.hide(slowReveal: true, orientation: "right")
    // A new instance (the guard, or the next launch) restores from the same file.
    #expect(SystemDock(preferences: preferences, journalURL: url, live: nil) {}.restore())
    #expect(preferences.values["tilesize"] as? Double == 44)
    #expect(preferences.values["autohide-time-modifier"] == nil)
    #expect(preferences.values["orientation"] == nil)
  }

  @Test("a Dock already hidden by another app is recorded as macOS's defaults")
  func foreign() throws {
    let preferences = FakeDockPreferences()
    preferences.values = ["autohide": true, "autohide-delay": 1000.0, "tilesize": 1.0]
    let hidden = SystemDock.hiddenLiveState(orientation: "bottom")
    let live = FakeLiveDock(shown: hidden, minimized: 2)
    let dock = SystemDock(preferences: preferences, journalURL: journalURL(), live: live) {}
    #expect(dock.looksReplaced)
    try dock.hide(slowReveal: false)
    #expect(dock.restore())
    #expect(preferences.values.isEmpty)
    // Live, the other app's hidden Dock is not what the user had: macOS's defaults.
    #expect(live.applied.last == LiveDockState.macOSDefaults)
  }

  @Test("with a window minimised, the Dock is hidden and given back live, without a restart")
  func liveRoundTrip() throws {
    let preferences = userPreferences()
    let before = NSDictionary(dictionary: preferences.values)
    var restarts = 0
    let live = FakeLiveDock(shown: userShown, minimized: 1)
    let dock = SystemDock(preferences: preferences, journalURL: journalURL(), live: live) { restarts += 1 }
    #expect(try dock.hide(slowReveal: true, orientation: "left") == .live)
    #expect(restarts == 0)
    #expect(dock.awaitsRestart)
    #expect(live.applied == [SystemDock.hiddenLiveState(orientation: "left")])
    // The values the Dock reads only at launch are written all the same.
    #expect(preferences.values["autohide-delay"] as? Double == 1000)
    #expect(preferences.values["autohide-time-modifier"] as? Double == 60)
    // Still a window minimised: no restart yet. Once none is left, the hide completes.
    #expect(!dock.completeHide())
    live.minimized = 0
    #expect(dock.completeHide())
    #expect(restarts == 1)
    #expect(!dock.awaitsRestart)
    #expect(!dock.completeHide())
    // A window minimised again: the restore stays live too.
    live.minimized = 1
    #expect(dock.restore())
    #expect(restarts == 1)
    #expect(live.applied.last == userShown)
    #expect(NSDictionary(dictionary: preferences.values) == before)
  }

  @Test("unknown minimised windows count as some: live, never a restart that would show them")
  func unknownMinimised() throws {
    var restarts = 0
    let live = FakeLiveDock(shown: userShown, minimized: nil)
    let dock = SystemDock(preferences: userPreferences(), journalURL: journalURL(), live: live) { restarts += 1 }
    #expect(try dock.hide(slowReveal: false) == .live)
    #expect(!dock.completeHide())
    #expect(dock.restore())
    #expect(restarts == 0)
  }

  @Test("giving back restarts a Dock that started hidden when the user auto-hides it")
  func restoreDecision() {
    let hidden = Date(timeIntervalSince1970: 1000)
    let later = Date(timeIntervalSince1970: 2000)
    let earlier = Date(timeIntervalSince1970: 500)
    func restarts(_ minimized: Int?, autohide: Bool, started: Date?) -> Bool {
      SystemDock.restartsToRestore(
        minimizedWindows: minimized, userAutohide: autohide, dockStarted: started, hiddenSince: hidden)
    }
    #expect(restarts(0, autohide: false, started: earlier))
    #expect(!restarts(1, autohide: false, started: later))
    #expect(!restarts(nil, autohide: true, started: earlier))
    // Started with the 1000 s reveal delay: live, the user's auto-hidden Dock would never come.
    #expect(restarts(1, autohide: true, started: later))
    #expect(restarts(nil, autohide: true, started: later))
    #expect(!restarts(1, autohide: true, started: nil))
  }

  @Test("the live values come from the journal, else from what the Dock showed")
  func restoredLiveState() {
    let journal = SystemDock.Journal(
      values: ["autohide": true, "tilesize": 60.0], absent: ["magnification", "launchanim", "orientation"],
      live: LiveDockState(
        autohide: false, tileSize: 30, magnification: true, launchAnimations: false, orientation: "right"),
      saved: nil)
    #expect(
      SystemDock.restoredLiveState(journal: journal)
        == LiveDockState(
          autohide: true, tileSize: 60, magnification: true, launchAnimations: false, orientation: "right"))
  }

  @Test("CoreDock's icon size and edges map to the preferences' values")
  func coreDockMapping() {
    #expect(SystemLiveDock.coreDockTileSize(16) == 0)
    #expect(SystemLiveDock.coreDockTileSize(128) == 1)
    #expect(SystemLiveDock.coreDockTileSize(44) == 0.25)
    #expect(SystemLiveDock.points(SystemLiveDock.coreDockTileSize(1)) == 1)
    #expect(SystemLiveDock.points(-0.13392857) == 1)
    for edge in ["bottom", "left", "right"] {
      #expect(SystemLiveDock.edgeName(SystemLiveDock.edgeNumber(edge)) == edge)
    }
  }
}
