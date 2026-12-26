// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import Testing

@testable import Tools

@Suite("Tools")
struct ToolsTests {
  @Test("only regular apps are offered, never Tsukumo or the Finder, sorted by name")
  func quitCandidates() {
    let apps = [
      QuitCandidate.RunningApp(pid: 10, name: "Safari", bundleID: "com.apple.Safari", isRegular: true),
      QuitCandidate.RunningApp(pid: 11, name: "Finder", bundleID: "com.apple.finder", isRegular: true),
      QuitCandidate.RunningApp(pid: 12, name: "Tsukumo", bundleID: "dev.local.tsukumo", isRegular: true),
      QuitCandidate.RunningApp(pid: 13, name: "Helper", bundleID: "com.example.helper", isRegular: false),
      QuitCandidate.RunningApp(pid: 14, name: "anki", bundleID: "net.ankiweb", isRegular: true),
      QuitCandidate.RunningApp(pid: 15, name: nil, bundleID: "com.example.nameless", isRegular: true),
    ]
    let names = QuitCandidate.candidates(from: apps, ownPID: 12).map(\.name)
    #expect(names == ["anki", "Safari"])
  }

  @Test("external disks and images can be ejected, the startup disk and network shares not")
  func ejectRule() {
    typealias Flags = SystemActions.VolumeFlags
    #expect(SystemActions.offersEject(Flags(isInternal: false, isLocal: true)))
    #expect(SystemActions.offersEject(Flags(isInternal: true, isRemovable: true, isLocal: true)))
    #expect(!SystemActions.offersEject(Flags(isInternal: true, isLocal: true)))
    #expect(!SystemActions.offersEject(Flags(isInternal: false, isLocal: true, isRoot: true)))
    #expect(!SystemActions.offersEject(Flags(isInternal: false, isLocal: false)))
  }

  @Test("Keep Awake lengths")
  func lengths() {
    #expect(KeepAwake.Length.quarter.seconds == 900)
    #expect(KeepAwake.Length.twoHours.seconds == 7200)
    #expect(KeepAwake.Length.indefinitely.seconds == nil)
  }

  @MainActor
  @Test("Keep Awake holds an assertion only while on")
  func keepAwake() throws {
    let keepAwake = KeepAwake()
    keepAwake.length = .quarter
    keepAwake.start()
    #expect(keepAwake.isOn)
    let end = try #require(keepAwake.end)
    #expect(abs(end.timeIntervalSinceNow - 900) < 5)
    keepAwake.keepsDisplayOn = false
    #expect(keepAwake.isOn)
    #expect(abs((keepAwake.end?.timeIntervalSinceNow ?? 0) - 900) < 5)
    keepAwake.stop()
    #expect(!keepAwake.isOn && keepAwake.end == nil)
  }

  @Test("the Dock's preference reads as absent, on, off or managed")
  func spacesSetting() {
    #expect(SpacesOrder.Setting(raw: nil, isForced: false) == .absent)
    #expect(SpacesOrder.Setting(raw: true as NSNumber, isForced: false) == .on)
    #expect(SpacesOrder.Setting(raw: false as NSNumber, isForced: false) == .off)
    #expect(SpacesOrder.Setting(raw: false as NSNumber, isForced: true) == .managed)
    #expect(SpacesOrder.Setting(raw: "no" as NSString, isForced: false) == .managed)
  }

  @Test("letting go puts back the original only while the order is still fixed")
  func spacesRestore() {
    #expect(SpacesOrder.restore(baseline: .absent, current: .off) == .removeKey)
    #expect(SpacesOrder.restore(baseline: .on, current: .off) == .rearrange)
    #expect(SpacesOrder.restore(baseline: .off, current: .off) == nil)
    // The user turned rearranging back on in System Settings: their choice stands.
    #expect(SpacesOrder.restore(baseline: .absent, current: .on) == nil)
  }

  @Test("the first ⌘Q is held back with a hint, a second one in time quits, a late one starts over")
  func quitGuard() {
    var state = QuitGuardCore.State(frontPID: 42, frontIsProtected: true)
    #expect(QuitGuardCore.decide(isRepeat: false, now: 10, state: &state) == .hint(42))
    #expect(QuitGuardCore.decide(isRepeat: true, now: 10.5, state: &state) == .hold)
    #expect(QuitGuardCore.decide(isRepeat: false, now: 11, state: &state) == .pass)
    #expect(QuitGuardCore.decide(isRepeat: false, now: 20, state: &state) == .hint(42))
    #expect(QuitGuardCore.decide(isRepeat: false, now: 22, state: &state) == .hint(42))
    // Holding ⌘Q past the window lets the key repeat through.
    #expect(QuitGuardCore.decide(isRepeat: true, now: 23.6, state: &state) == .pass)
    // Another app in front: its first ⌘Q is held back on its own.
    state.frontPID = 7
    #expect(QuitGuardCore.decide(isRepeat: false, now: 22.2, state: &state) == .hint(7))
    state.frontIsProtected = false
    #expect(QuitGuardCore.decide(isRepeat: false, now: 22.3, state: &state) == .pass)
  }

  @Test("only ⌘Q alone is guarded")
  func quitChord() {
    let core = QuitGuardCore()
    core.setFrontmost(pid: 5, isProtected: true)
    #expect(core.decide(keyCode: 12, flags: [.maskCommand, .maskControl], isRepeat: false, now: 1) == .pass)
    #expect(core.decide(keyCode: 13, flags: .maskCommand, isRepeat: false, now: 1) == .pass)
    #expect(core.decide(keyCode: 12, flags: [], isRepeat: false, now: 1) == .pass)
    #expect(core.decide(keyCode: 12, flags: .maskCommand, isRepeat: false, now: 1) == .hint(5))
  }

  @Test("the Shortcuts widget: four buttons; dark mode needs the switch, Eject a disk")
  func shortcuts() {
    #expect(Shortcut.allCases == [.keepAwake, .darkMode, .lock, .eject])
    #expect(Shortcut.keepAwake.isEnabled(canSwitchAppearance: false, ejectableCount: 0))
    #expect(Shortcut.lock.isEnabled(canSwitchAppearance: false, ejectableCount: 0))
    #expect(!Shortcut.darkMode.isEnabled(canSwitchAppearance: false, ejectableCount: 0))
    #expect(Shortcut.darkMode.isEnabled(canSwitchAppearance: true, ejectableCount: 0))
    #expect(!Shortcut.eject.isEnabled(canSwitchAppearance: true, ejectableCount: 0))
    #expect(Shortcut.eject.isEnabled(canSwitchAppearance: true, ejectableCount: 2))
    #expect(Shortcut.keepAwake.symbol(isOn: true) != Shortcut.keepAwake.symbol(isOn: false))
  }
}
