// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreAudio
import Foundation
import Observation

/// The microphone (DESIGN.md §2.4.1, from the Vorssaint inventory): the input macOS
/// records from, and a mute that works on any input. A device with a mute control is
/// muted with it; one without (the MacBook's built-in microphone) has its input volume
/// set to zero. What was there before is written down **before** the change. A mute
/// outlives quitting Tsukumo on purpose (a microphone that comes back on by itself is
/// worse than one that stays silent); turning Sound off and "Uninstall" give every
/// input back (`SoundModule.restoreSystemState()`). Nothing is recorded, so no
/// microphone permission is needed.
@MainActor
@Observable
final class Microphone {
  private(set) var inputs: [AudioDevice] = []
  private(set) var defaultID: AudioObjectID?
  /// The default input is muted by Tsukumo and still reads muted.
  private(set) var isMuted = false
  /// The default input has a mute control or an input volume.
  private(set) var canMute = false
  /// After every change of state, for the menu bar symbol and the notch notice.
  @ObservationIgnored var onChange: (() -> Void)?

  /// Device UID → what muting replaced: `muteControl` or the input volume before.
  static let savedKey = "sound.microphone.muted"
  static let muteControl: Float = -1
  @ObservationIgnored private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  private var saved: [String: Float] {
    get { (defaults.dictionary(forKey: Self.savedKey) as? [String: Double] ?? [:]).mapValues(Float.init) }
    set {
      if newValue.isEmpty {
        defaults.removeObject(forKey: Self.savedKey)
      } else {
        defaults.set(newValue.mapValues(Double.init), forKey: Self.savedKey)
      }
    }
  }

  func refresh() {
    inputs = Self.inputDevices()
    defaultID = Self.defaultInputID()
    guard let id = defaultID, let uid = Self.uid(of: id) else {
      canMute = false
      isMuted = false
      return
    }
    canMute = !Self.muteControls(of: id).isEmpty || !Self.volumeControls(of: id).isEmpty
    // Unmuted elsewhere (System Settings, the device itself): the note is stale.
    if let value = saved[uid], !Self.readsMuted(id, replaced: value) { saved[uid] = nil }
    isMuted = saved[uid] != nil
  }

  func setMuted(_ muted: Bool) {
    if muted { mute() } else { unmuteAll() }
    refresh()
    onChange?()
  }

  func toggle() {
    refresh()
    setMuted(!isMuted)
  }

  /// The default input or the device list changed. A mute follows the new default input.
  func systemChanged() {
    let before = defaultID
    let wasMuted = isMuted
    refresh()
    if wasMuted, defaultID != before {
      unmuteAll()
      mute()
      refresh()
    }
    onChange?()
  }

  func select(_ device: AudioDevice) {
    _ = CoreAudioProperty.write(
      AudioObjectID(kAudioObjectSystemObject), CoreAudioProperty.address(kAudioHardwarePropertyDefaultInputDevice),
      value: device.id)
    systemChanged()
  }

  private func mute() {
    guard let id = Self.defaultInputID(), let uid = Self.uid(of: id), saved[uid] == nil else { return }
    let mutes = Self.muteControls(of: id)
    if !mutes.isEmpty {
      saved[uid] = Self.muteControl
      for address in mutes { _ = CoreAudioProperty.write(id, address, value: UInt32(1)) }
      return
    }
    let volumes = Self.volumeControls(of: id)
    guard let volume = Self.volume(of: id, volumes) else { return }
    saved[uid] = volume
    for address in volumes { _ = CoreAudioProperty.write(id, address, value: Float32(0)) }
  }

  /// Gives back every input Tsukumo muted that is connected; the others wait for
  /// the next call (start, stop, a toggle).
  func unmuteAll() {
    var notes = saved
    for (uid, value) in notes {
      guard let id = Self.deviceID(forUID: uid) else { continue }
      if value == Self.muteControl {
        for address in Self.muteControls(of: id) { _ = CoreAudioProperty.write(id, address, value: UInt32(0)) }
      } else {
        for address in Self.volumeControls(of: id) { _ = CoreAudioProperty.write(id, address, value: Float32(value)) }
      }
      notes[uid] = nil
    }
    if notes.count != saved.count { saved = notes }
  }

  // MARK: Core Audio

  /// Listens for the default input and the device list; the closure removes the listeners.
  func observe() -> @MainActor () -> Void {
    let system = AudioObjectID(kAudioObjectSystemObject)
    let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      MainActor.assumeIsolated { self?.systemChanged() }
    }
    let addresses = [kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDevices].map {
      CoreAudioProperty.address($0)
    }
    for address in addresses {
      var mutable = address
      AudioObjectAddPropertyListenerBlock(system, &mutable, .main, block)
    }
    return {
      for address in addresses {
        var mutable = address
        AudioObjectRemovePropertyListenerBlock(system, &mutable, .main, block)
      }
    }
  }

  static func readsMuted(_ id: AudioObjectID, replaced value: Float) -> Bool {
    if value == muteControl {
      let reads = muteControls(of: id).compactMap { CoreAudioProperty.read(id, $0, initial: UInt32(0)) }
      return reads.contains(1)
    }
    return (volume(of: id, volumeControls(of: id)) ?? 1) < 0.01
  }

  private static func muteControls(of id: AudioObjectID) -> [AudioObjectPropertyAddress] {
    CoreAudioProperty.controls(of: id, selectors: [kAudioDevicePropertyMute], scope: kAudioObjectPropertyScopeInput)
  }

  private static func volumeControls(of id: AudioObjectID) -> [AudioObjectPropertyAddress] {
    CoreAudioProperty.controls(
      of: id, selectors: [kAudioDevicePropertyVolumeScalar], scope: kAudioObjectPropertyScopeInput)
  }

  private static func volume(of id: AudioObjectID, _ addresses: [AudioObjectPropertyAddress]) -> Float? {
    let values = addresses.compactMap { CoreAudioProperty.read(id, $0, initial: Float32(0)) }
    return values.isEmpty ? nil : values.reduce(0, +) / Float(values.count)
  }

  static func defaultInputID() -> AudioObjectID? {
    CoreAudioProperty.read(
      AudioObjectID(kAudioObjectSystemObject), CoreAudioProperty.address(kAudioHardwarePropertyDefaultInputDevice),
      initial: AudioObjectID(kAudioObjectUnknown)
    ).flatMap { $0 == kAudioObjectUnknown ? nil : $0 }
  }

  private static func uid(of id: AudioObjectID) -> String? {
    CoreAudioProperty.string(of: id, CoreAudioProperty.address(kAudioDevicePropertyDeviceUID))
  }

  private static func deviceID(forUID uid: String) -> AudioObjectID? {
    allDeviceIDs().first { self.uid(of: $0) == uid }
  }

  private static func allDeviceIDs() -> [AudioObjectID] {
    CoreAudioProperty.array(
      of: AudioObjectID(kAudioObjectSystemObject), CoreAudioProperty.address(kAudioHardwarePropertyDevices))
  }

  /// Visible devices with input streams, by name; Core Audio's private aggregates left out.
  static func inputDevices() -> [AudioDevice] {
    allDeviceIDs().compactMap { id -> AudioDevice? in
      let hidden = CoreAudioProperty.read(
        id, CoreAudioProperty.address(kAudioDevicePropertyIsHidden), initial: UInt32(0))
      let streams = CoreAudioProperty.address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
      guard hidden != 1, CoreAudioProperty.dataSize(of: id, streams) > 0, let uid = uid(of: id),
        !CoreAudioBackend.isInternalAggregate(uid: uid)
      else { return nil }
      if #available(macOS 14.4, *), uid.hasPrefix(ProcessTap.aggregateUIDPrefix) { return nil }
      let name = CoreAudioProperty.string(of: id, CoreAudioProperty.address(kAudioObjectPropertyName)) ?? uid
      let transport =
        CoreAudioProperty.read(id, CoreAudioProperty.address(kAudioDevicePropertyTransportType), initial: UInt32(0))
        ?? 0
      return AudioDevice(id: id, uid: uid, name: name, kind: AudioDeviceKind(transportType: transport))
    }
    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
}
