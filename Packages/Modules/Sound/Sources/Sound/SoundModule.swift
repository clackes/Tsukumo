// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// Mac audio (DESIGN.md §2.4.1), phase 1: quick output switching and blocking
/// of Music. Menu bar item with popover; the Core Audio listeners and
/// the launch observer live in the `ResourceBag`, so when off there is nothing.
///
/// Planned extension: per-app volume and output with process taps (spike 27)
/// will come in here as a second service, started in `start()` only if needed.
@MainActor
public final class SoundModule: TsukumoModule {
  public nonisolated static let descriptor = ModuleDescriptor(
    id: "sound",
    nameKey: "Sound",
    summaryKey: "Switch outputs and set the volume of each app.",
    guideKey: "Click the menu bar item to choose the output and set the volume of each app.",
    group: .system,
    symbol: "speaker.wave.2",
    tint: .pink,
    permissions: [],
    energyClass: .zero
  )

  private static let statusItemName = "tsukumo.sound"

  private let context: ModuleContext
  private let settingsModel = SoundSettingsModel()
  private var audio: SoundModel?
  private var microphone: Microphone?
  private var micHotkey: ResourceBag.Token?
  private var registeredHotkey: Hotkey?
  private var blocker: MusicBlocker?
  private var statusItem: StatusItemSurface?
  private var popover: StatusPopover?
  private var notice: ScreenNotice?
  /// Widgets of this module on screen in an island.
  private var visibleWidgets = 0

  public init(context: ModuleContext) {
    self.context = context
  }

  public func start() async throws {
    let prefs: SoundPrefs = context.settings.value(forKey: "prefs", moduleID: Self.descriptor.id) ?? SoundPrefs()
    settingsModel.prefs = prefs

    let backend = CoreAudioBackend()
    // The writable mixer exists only since 14.4 (public process taps). Tsukumo's
    // target is 26.0, so it is always available at runtime; the
    // `#available` is for the compiler because `ProcessTap` requires it.
    let mixer: (any ProcessVolumeController)?
    if #available(macOS 14.4, *) {
      mixer = CoreAudioProcessVolume { [weak backend] in
        guard let backend, let id = backend.defaultOutputID() else { return nil }
        return backend.outputUID(of: id)
      }
    } else {
      mixer = nil
    }
    let audio = SoundModel(backend: backend, mixer: mixer)
    audio.includeSystemEffects = prefs.includeSystemEffects
    connectHeadphones(audio, prefs: prefs)
    audio.refresh()
    self.audio = audio
    let microphone = startMicrophone()
    SoundWidgets.register(audio: audio, context: context) { [weak self] visible in
      self?.viewerChanged(visible)
    }
    if let mixer {
      // The controller holds the taps: tearing it down frees aggregate devices and IOProcs.
      context.resources.add(.observer) { mixer.tearDown() }
    }

    let surface = context.surfaces.makeStatusItem(
      autosaveName: Self.statusItemName,
      content: Self.content(for: audio, microphone: microphone),
      moduleID: context.moduleID,
      in: context.resources
    )
    statusItem = surface
    if let button = surface.item?.button { installPopover(on: button, audio: audio) }

    let stopObserving = backend.observe { [weak self] change in self?.audioChanged(change) }
    context.resources.add(.observer, cancel: stopObserving)

    // After unlock and wake the mixer's aggregates may stay stopped:
    // they are recreated. Notifications only, no timer.
    let workspace = NSWorkspace.shared.notificationCenter
    let distributed = DistributedNotificationCenter.default()
    for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
      nonisolated(unsafe) let token = workspace.addObserver(
        forName: name, object: nil, queue: .main
      ) { [weak self] _ in MainActor.assumeIsolated { self?.audio?.rebuildMixer() } }
      context.resources.add(.observer) { workspace.removeObserver(token) }
    }
    nonisolated(unsafe) let unlock = distributed.addObserver(
      forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
    ) { [weak self] _ in MainActor.assumeIsolated { self?.audio?.rebuildMixer() } }
    context.resources.add(.observer) { distributed.removeObserver(unlock) }

    blocker = MusicBlocker(resources: context.resources, prefs: prefs)
    settingsModel.onChange = { [weak self] prefs in self?.apply(prefs) }
    await registerResponders()
  }

  /// The microphone shortcut, and the Undo on the headphones card: one suspended task
  /// on the responses channel, woken only when a card button is pressed.
  private func registerResponders() async {
    registerMicHotkey()
    let (stream, subscription) = await context.events.subscribe(to: .notchAlertResponses)
    context.resources.addSubscription(subscription)
    let task = Task { [weak self] in
      for await response in stream {
        switch response.actionID {
        case Self.undoHeadphones.id: self?.audio?.undoHeadphones()
        case HeadphonesCard.switchBackID: self?.audio?.switchBackFromHeadphones()
        default: continue
        }
      }
    }
    context.resources.addTask(task)
  }

  /// On the headphones card under the notch (NotchNook's cards).
  static let undoHeadphones = NotchAlert.Action(
    id: "sound.undoHeadphones", title: String(localized: "Undo"), symbol: "arrow.uturn.backward", isPrimary: true)

  private func startMicrophone() -> Microphone {
    let microphone = Microphone()
    microphone.refresh()
    microphone.onChange = { [weak self] in self?.updateStatusItem() }
    context.resources.add(.observer, cancel: microphone.observe())
    self.microphone = microphone
    return microphone
  }

  /// The mute shortcut, while Sound is on. A notice in the notch says what it did.
  private func registerMicHotkey() {
    if let micHotkey { context.resources.cancel(micHotkey) }
    micHotkey = nil
    settingsModel.hotkeyProblem = nil
    registeredHotkey = settingsModel.prefs.micMuteHotkey
    guard let hotkey = registeredHotkey else { return }
    do {
      let subscription = try context.hotkeys.register(hotkey) { [weak self] in self?.toggleMicrophone() }
      micHotkey = context.resources.addHotkey(subscription)
    } catch HotkeyError.unsupportedCombination {
      settingsModel.hotkeyProblem = String(localized: "The shortcut needs ⌘ or ⌃.")
    } catch {
      settingsModel.hotkeyProblem = String(localized: "Shortcut already in use.")
    }
  }

  private func toggleMicrophone() {
    guard let microphone else { return }
    microphone.toggle()
    let alert =
      microphone.isMuted
      ? NotchAlert(
        symbol: "mic.slash.fill", short: String(localized: "Off"), title: String(localized: "Microphone muted"),
        tint: .red)
      : NotchAlert(
        symbol: "mic.fill", short: String(localized: "On"), title: String(localized: "Microphone on"), tint: .green)
    let events = context.events
    Task { await events.publish(alert, on: .notchAlerts) }
  }

  /// Says what the headphones guard did: beside the notch, or in a small pill.
  private func announce(_ outcome: HeadphonesGuard.Outcome) {
    let alert: NotchAlert
    switch outcome {
    case .lowered(let level):
      let percent = VolumeScale.percent(level)
      alert = NotchAlert(
        symbol: "speaker.wave.1.fill", short: "\(percent)%",
        title: String(localized: "Headphones gone: volume \(percent)%"), tint: .orange, actions: [Self.undoHeadphones])
    case .muted:
      alert = NotchAlert(
        symbol: "speaker.slash.fill", short: String(localized: "Muted"),
        title: String(localized: "Headphones gone: sound muted"), tint: .orange, actions: [Self.undoHeadphones])
    }
    let notice = self.notice ?? ScreenNotice()
    self.notice = notice
    context.events.notify(alert, fallback: notice)
  }

  /// The headphones guard and the card when they connect, with their notices.
  private func connectHeadphones(_ audio: SoundModel, prefs: SoundPrefs) {
    audio.headphones = prefs.headphones
    audio.onHeadphonesLeft = { [weak self] outcome in self?.announce(outcome) }
    audio.announcesHeadphones = prefs.announcesHeadphones
    audio.onHeadphonesArrived = { [weak self] headphones, _ in self?.announceArrival(of: headphones) }
  }

  /// Headphones became the output: their card, or a small pill without the Island.
  private func announceArrival(of headphones: AudioDevice) {
    let notice = self.notice ?? ScreenNotice()
    self.notice = notice
    context.events.notify(HeadphonesCard.alert(for: headphones), fallback: notice)
  }

  /// Every input Tsukumo muted gets its sound back: Sound turned off, or Uninstall.
  public static func restoreSystemState() {
    Microphone().unmuteAll()
  }

  private func installPopover(on button: NSStatusBarButton, audio: SoundModel) {
    let popover = StatusPopover(button: button) { [weak self] in
      AnyView(SoundPopoverView(model: audio, microphone: self?.microphone))
    }
    popover.onVisibilityChange = { [weak self, weak audio] open in
      audio?.isPresented = open || (self?.visibleWidgets ?? 0) > 0
      if open {
        audio?.refresh()
        self?.microphone?.refresh()
      }
    }
    self.popover = popover
    context.resources.add(.window) { popover.invalidate() }
  }

  public func stop() async {
    settingsModel.onChange = nil
    blocker = nil
    notice?.close()
    notice = nil
    popover = nil
    statusItem = nil
    audio = nil
    microphone = nil
    micHotkey = nil
  }

  public var settings: AnyView { AnyView(SoundSettingsView(model: settingsModel)) }

  /// The tab in Tsukumo's panel: the same view as the popover, live while shown.
  public var panel: AnyView? {
    guard let audio else { return nil }
    return AnyView(
      SoundPopoverView(model: audio, microphone: microphone, showsHeader: false)
        .onAppear { [weak self] in self?.viewerChanged(true) }
        .onDisappear { [weak self] in self?.viewerChanged(false) })
  }

  /// A widget or the panel tab appeared or left: the mixer list is live only while seen.
  private func viewerChanged(_ visible: Bool) {
    guard let audio else { return }
    visibleWidgets = max(0, visibleWidgets + (visible ? 1 : -1))
    audio.isPresented = visibleWidgets > 0 || popover?.isOpen == true
    if visible {
      audio.refresh()
      microphone?.refresh()
    }
  }

  private func audioChanged(_ change: AudioChange) {
    guard let audio else { return }
    audio.handle(change)
    updateStatusItem()
  }

  private func updateStatusItem() {
    guard let audio else { return }
    statusItem?.updateIfChanged(Self.content(for: audio, microphone: microphone))
  }

  private func apply(_ prefs: SoundPrefs) {
    try? context.settings.set(prefs, forKey: "prefs", moduleID: Self.descriptor.id)
    audio?.includeSystemEffects = prefs.includeSystemEffects
    audio?.headphones = prefs.headphones
    audio?.announcesHeadphones = prefs.announcesHeadphones
    blocker?.update(prefs: prefs)
    if prefs.micMuteHotkey != registeredHotkey { registerMicHotkey() }
  }

  /// A muted microphone shows in the menu bar while it lasts.
  private static func content(for audio: SoundModel, microphone: Microphone?) -> StatusItemContent {
    guard microphone?.isMuted == true else {
      return StatusItemContent(symbol: audio.statusSymbol, accessibilityLabel: String(localized: "Sound"))
    }
    return StatusItemContent(
      symbol: "mic.slash.fill", accessibilityLabel: String(localized: "Sound, microphone muted"))
  }
}
