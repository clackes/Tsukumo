// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

// MARK: Profiles at their times (DockFix's schedule)

extension DockModule {
  /// Switches to the profile whose time came while Tsukumo was off, then waits for the
  /// next time; again after a wake and when the clock or the time zone changes.
  func followSchedule() {
    let resources = context.resources
    resources.add(.task) { [scheduler] in scheduler.stop() }
    let workspace = NSWorkspace.shared.notificationCenter
    resources.addObserver(NSWorkspace.didWakeNotification, center: workspace) { [weak self] in self?.checkSchedule() }
    for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
      resources.addObserver(name) { [weak self] in self?.checkSchedule() }
    }
    checkSchedule()
  }

  func checkSchedule(now: Date = Date()) {
    let before = profiles
    if let target = profiles.profile(forTimeAt: now, calendar: .current) {
      switchProfile(target)
    } else if profiles != before {
      saveProfiles()
    }
    scheduler.wait(until: DockSchedule.next(profiles.schedule, after: now, calendar: .current)) { [weak self] in
      self?.checkSchedule()
    }
  }

  /// The times from Settings; they count from the next one on.
  func setSchedule(_ times: [DockProfileTime]) {
    profiles.setSchedule(times, now: Date())
    saveProfiles()
    checkSchedule()
  }
}
