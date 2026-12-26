// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DockSystem
import ModuleKit
import PrivateBridges

// MARK: Apple's Dock

extension DockModule {
  /// Hides or shows Apple's Dock as the settings say. Another dock replacement's
  /// hidden Dock is left alone unless the user takes it over.
  func applySystemDock(takingOver: Bool) {
    guard preferences.hidesSystemDock else {
      restoreSystemDock()
      return
    }
    if !systemDock.isHidden, systemDock.looksReplaced, !takingOver {
      systemDockStatus = .hiddenByAnotherApp
      return
    }
    do {
      let outcome = try systemDock.hide(
        slowReveal: preferences.hidesInFullScreen, orientation: preferences.systemDockOrientation)
      systemDockStatus = .hidden
      startGuard()
      if outcome == .restarted {
        releaseScreenSpace()
        systemDockItems.refreshSoon()
      }
      completeSystemDockHideWhenIdle()
    } catch {
      systemDockStatus = .failed(error.localizedDescription)
    }
  }

  /// When the Dock restarts already hidden, macOS can keep reserving its old space in
  /// `visibleFrame` (64 pt for over ten minutes on 22 Dec 2026, also across a `killall
  /// Dock`); turning auto-hide on live through CoreDock releases it at once. Sent twice,
  /// because the new Dock process comes up 110–320 ms after the restart and a call
  /// before that is lost.
  private func releaseScreenSpace() {
    context.resources.addTask(
      Task { [weak self] in
        for delay in [1.5, 3.0] {
          try? await Task.sleep(for: .seconds(delay))
          guard !Task.isCancelled, self?.systemDock.isHidden == true else { return }
          CoreDockBridge.setAutoHideEnabled(true)
        }
      })
  }

  /// Apple's Dock hidden live still has the user's reveal delay, so it can peek out at
  /// its edge; it restarts hidden for good once no window is minimised into it, a few
  /// seconds after the last one came back (a restart would put them on screen).
  func completeSystemDockHideWhenIdle() {
    guard systemDock.awaitsRestart, systemDockItems.minimized.isEmpty else {
      hideCompletion?.cancel()
      hideCompletion = nil
      return
    }
    guard hideCompletion == nil else { return }
    hideCompletion = Task { [weak self] in
      try? await Task.sleep(for: .seconds(5))
      guard let self, !Task.isCancelled else { return }
      self.hideCompletion = nil
      guard self.systemDockItems.minimized.isEmpty, self.systemDock.completeHide() else { return }
      self.releaseScreenSpace()
      self.systemDockItems.refreshSoon()
    }
  }

  func restoreSystemDock() {
    hideCompletion?.cancel()
    hideCompletion = nil
    if systemDock.isHidden { systemDock.restore() }
    if let guardToken { context.resources.cancel(guardToken) }
    guardToken = nil
    systemDockStatus = .shown
  }

  /// `DockGuard` waits for Tsukumo to exit and gives Apple's Dock back if the journal
  /// is still there (a crash or a kill). A clean stop deletes the journal first, then
  /// ends the guard.
  private func startGuard() {
    guard guardToken == nil else { return }
    guardRestarts = 0
    launchGuard()
  }

  private func launchGuard() {
    guard let url = Bundle.main.url(forAuxiliaryExecutable: "DockGuard") else { return }
    let process = Process()
    process.executableURL = url
    process.arguments = [String(ProcessInfo.processInfo.processIdentifier), systemDock.journalURL.path]
    process.terminationHandler = { [weak self] process in
      guard let self else { return }
      let pid = process.processIdentifier
      Task { @MainActor in self.guardDidExit(pid: pid) }
    }
    do {
      try process.run()
    } catch {
      return
    }
    guardPID = process.processIdentifier
    guardToken = context.resources.add(.process) {
      // A stop on purpose: no restart.
      process.terminationHandler = nil
      if process.isRunning { process.terminate() }
    }
  }

  /// The guard only exits by itself after Tsukumo has, so while Tsukumo runs an exit
  /// means it was killed. It is started again while Apple's Dock is still hidden,
  /// a few times at most, so a guard that cannot run does not loop (22 Dec 2026: a
  /// `kill -9` of the guard left the Dock unguarded until the next launch).
  private func guardDidExit(pid: pid_t) {
    guard pid == guardPID, let token = guardToken else { return }
    context.resources.cancel(token)
    guardToken = nil
    guard systemDock.isHidden, guardRestarts < Self.guardRestartLimit else { return }
    guardRestarts += 1
    launchGuard()
  }
}
