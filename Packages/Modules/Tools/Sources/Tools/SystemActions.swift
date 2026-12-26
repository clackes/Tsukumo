// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-FileCopyrightText: 2026 Vorssaint
// SPDX-License-Identifier: GPL-3.0-only

// Quick toggles. The dark-mode switch, the immediate lock and the eject rule follow
// Vorssaint's QuickTogglesService (GPL-3.0-or-later); see Docs/RESEARCH-VORSSAINT.md.

import AppKit
import Foundation

enum SystemActions {
  // MARK: Appearance

  private typealias AppearanceGet = @convention(c) () -> Bool
  private typealias AppearanceSet = @convention(c) (Bool) -> Void

  /// The WindowServer's appearance switch (private SkyLight, the one System Settings
  /// flips): instant and with no Automation consent. Resolved once and guarded: if it
  /// ever leaves, the row disappears instead of failing.
  private static let appearance: (get: AppearanceGet, set: AppearanceSet)? = {
    guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
      let get = dlsym(handle, "SLSGetAppearanceThemeLegacy"),
      let set = dlsym(handle, "SLSSetAppearanceThemeLegacy")
    else { return nil }
    return (unsafeBitCast(get, to: AppearanceGet.self), unsafeBitCast(set, to: AppearanceSet.self))
  }()

  static var canSwitchAppearance: Bool { appearance != nil }

  static var isDarkMode: Bool {
    appearance?.get() ?? (UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark")
  }

  static func setDarkMode(_ dark: Bool) {
    appearance?.set(dark)
  }

  // MARK: Screen

  private static let lockNow: (@convention(c) () -> Int32)? = {
    guard let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY),
      let symbol = dlsym(handle, "SACLockScreenImmediate")
    else { return nil }
    return unsafeBitCast(symbol, to: (@convention(c) () -> Int32).self)
  }()

  /// The system's own immediate lock; without it the screen saver stands in.
  @MainActor
  static func lockScreen() {
    if let lockNow {
      _ = lockNow()
    } else {
      startScreenSaver()
    }
  }

  static func turnDisplayOff() {
    run("/usr/bin/pmset", ["displaysleepnow"])
  }

  @MainActor
  static func startScreenSaver() {
    let url = URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
  }

  // MARK: Disks

  struct VolumeFlags: Equatable, Sendable {
    var isInternal = false
    var isRemovable = false
    var isEjectable = false
    var isLocal = true
    var isRoot = false
  }

  /// External disks and disk images, never the startup disk or a network share.
  static func offersEject(_ flags: VolumeFlags) -> Bool {
    flags.isLocal && !flags.isRoot && (!flags.isInternal || flags.isRemovable || flags.isEjectable)
  }

  static func ejectableVolumes() -> [URL] {
    let keys: [URLResourceKey] = [
      .volumeIsInternalKey, .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsLocalKey,
      .volumeIsRootFileSystemKey,
    ]
    let urls =
      FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
    return urls.filter { url in
      guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return false }
      return offersEject(
        VolumeFlags(
          isInternal: values.volumeIsInternal ?? false,
          isRemovable: values.volumeIsRemovable ?? false,
          isEjectable: values.volumeIsEjectable ?? false,
          isLocal: values.volumeIsLocal ?? false,
          isRoot: values.volumeIsRootFileSystem ?? (url.path == "/")))
    }
  }

  /// Ejects them off the main thread; returns how many stayed mounted.
  static func eject(_ urls: [URL]) async -> Int {
    await Task.detached(priority: .userInitiated) {
      var failed = 0
      for url in urls {
        do {
          try NSWorkspace.shared.unmountAndEjectDevice(at: url)
        } catch {
          failed += 1
        }
      }
      return failed
    }.value
  }

  // MARK: Finder

  private static var finder: CFString { "com.apple.finder" as CFString }

  static var showsHiddenFiles: Bool {
    CFPreferencesGetAppBooleanValue("AppleShowAllFiles" as CFString, finder, nil)
  }

  /// The Finder reads the flag only at launch, so it restarts (launchd brings it back).
  static func setShowsHiddenFiles(_ shown: Bool) {
    CFPreferencesSetAppValue("AppleShowAllFiles" as CFString, shown as CFBoolean, finder)
    CFPreferencesAppSynchronize(finder)
    run("/usr/bin/killall", ["Finder"])
  }

  /// The Finder draws desktop icons unless `CreateDesktop` is false.
  static var showsDesktopIcons: Bool {
    var exists: DarwinBoolean = false
    let value = CFPreferencesGetAppBooleanValue("CreateDesktop" as CFString, finder, &exists)
    return exists.boolValue ? value : true
  }

  static func setShowsDesktopIcons(_ shown: Bool) {
    CFPreferencesSetAppValue("CreateDesktop" as CFString, shown as CFBoolean, finder)
    CFPreferencesAppSynchronize(finder)
    run("/usr/bin/killall", ["Finder"])
  }

  private static func run(_ path: String, _ arguments: [String]) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    try? process.run()
  }
}
