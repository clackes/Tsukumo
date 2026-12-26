// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import EventKit
import MediaKit
import ModuleKit
import SwiftUI

/// Island on the notch: charging, playing track and controls.
///
/// At rest nothing runs: the collapsed panel is black and static, the mouse
/// is detected with an `NSTrackingArea`, battery and track arrive via events.
@MainActor
public final class IslandModule: TsukumoModule {
  public nonisolated static let descriptor = ModuleDescriptor(
    id: "island",
    nameKey: "Notch Island",
    summaryKey: "Music, calendar and a shelf in the notch.",
    guideKey: "Point at the notch, or click it, to open it. Swipe left with two fingers for its widgets.",
    group: .islands,
    symbol: "capsule.tophalf.filled",
    tint: .indigo,
    energyClass: .zero
  )

  static let activityDuration: Duration = .seconds(3)
  static let eventActivityDuration: Duration = .seconds(8)

  public private(set) var model: IslandModel?
  let context: ModuleContext
  var panel: IslandPanelController?
  var lockMedia: LockMediaController?
  /// The AirDrop under way and the timer that ends its status (IslandModule+AirDrop).
  var airDropSession: AirDropSession?
  var airDropTimer: ResourceBag.Token?
  var activityToken: ResourceBag.Token?
  var lockTokens: [ResourceBag.Token] = []
  /// The screen is locked: when another activity ends, the closed lock returns.
  var isScreenLocked = false
  /// Return of the island to the normal Space after unlock.
  var lockSpaceToken: ResourceBag.Token?
  var hudTapToken: ResourceBag.Token?
  /// Observer of the HUD's screen changes: lives and dies with the tap.
  var hudScreenToken: ResourceBag.Token?
  let hudPolicy = HUDPolicy()
  var brightnessRampToken: ResourceBag.Token?
  /// Level toward which the brightness is heading: repeated keys start from here.
  var brightnessTarget: Float?
  /// Open by hover, click or swipe (see `IslandModule+Widgets`).
  var isOpen = false
  var swipe = IslandSwipeRecognizer()
  /// Pointer over the closed island in click mode.
  private var isPeeking = false
  /// The one retry of a hover held back by typing (`IslandModule+Hover.swift`).
  var typingRetryToken: ResourceBag.Token?
  /// An opening or a closing waiting for its delay (NotchNook's open delay).
  var hoverDelayToken: ResourceBag.Token?
  var prepareToken: ResourceBag.Token?
  /// The music's stay in the closed notch after it paused (NotchNook's idle timeout).
  var lingerToken: ResourceBag.Token?
  var fullScreenToken: ResourceBag.Token?
  private var shelfMonitor: ShelfDragMonitor?
  var calendar: CalendarSource?
  var downloads: DownloadWatch?
  /// The last finished download's card and file, for its "Show in Finder".
  var finishedDownload: (alertID: UUID, url: URL)?
  var pocket: PocketController?
  var announcedEventID: String?
  var musicScript: MusicScriptBridge?
  var favoriteToken: ResourceBag.Token?
  private var artworkToken: ResourceBag.Token?
  var artworkKey: String?
  /// Clears the previous track's artwork if the new one never arrives.
  var artworkClearToken: ResourceBag.Token?
  var lyricsProvider: LyricsProvider?
  var lyrics: [LyricLine] = []
  var lyricsQuery: LyricsQuery?
  var lyricsFetchToken: ResourceBag.Token?
  var lyricsTickToken: ResourceBag.Token?

  public init(context: ModuleContext) {
    self.context = context
  }

  public func start() async throws {
    let model = IslandModel()
    self.model = model
    let id = Self.descriptor.id
    loadPreferences(into: model)
    observeWorkspace()
    let actions = IslandActions(
      tap: { [weak self] in self?.tapped() },
      send: { command in MediaCenter.shared.send(command) },
      removeFromShelf: { [weak self] id in self?.removeFromShelf(id) },
      airDropAll: { [weak self] in self?.sendWithAirDrop(self?.model?.shelf.map(\.url) ?? []) },
      seek: { [weak self] seconds in self?.seek(to: seconds) },
      toggleFavorite: { [weak self] in self?.toggleFavorite() },
      respond: { [weak self] alert, action in self?.respond(to: alert, with: action) },
      showPage: { [weak self] index in self?.showPage(index) }
    )
    registerWidgets(model: model, actions: actions)
    startBoard(model: model)
    let panel = IslandPanelController(model: model, actions: actions, resources: context.resources)
    lockMedia = LockMediaController(model: model, actions: actions, resources: context.resources)
    panel.onHover = { [weak self] inside in self?.hoverChanged(inside) }
    panel.onScroll = { [weak self] event in self?.scrolled(event) }
    self.panel = panel
    if model.shelfEnabled { startShelf() }
    context.resources.addObserver(NSApplication.didChangeScreenParametersNotification) { [weak self, weak panel] in
      panel?.relayout()
      self?.lockMedia?.relayout()
    }

    model.power = PowerStatus.current()
    PowerObserver.install(in: context.resources) { [weak self] in self?.powerChanged() }

    startMedia()

    model.artworkEnabled = context.settings.value(forKey: "artworkEnabled", moduleID: id) ?? false
    if model.artworkEnabled { startArtwork() }

    if needsLockObservers { startLockObservers() }
    if model.hudEnabled { startHUD() }

    model.calendarEnabled = context.settings.value(forKey: "calendarEnabled", moduleID: id) ?? false
    model.calendarAccess = CalendarSource.access
    if model.calendarEnabled { startCalendar() }
    if model.downloadActivityEnabled { startDownloads() }
    if model.pocketEnabled { startPocket() }
    await listenForAlerts()
  }

  public func stop() async {
    activityToken = nil
    lockTokens = []
    hudTapToken = nil
    hudScreenToken = nil
    brightnessRampToken = nil
    brightnessTarget = nil
    hudPolicy.set(HUDPolicy.State())
    shelfMonitor = nil
    calendar = nil
    announcedEventID = nil
    musicScript = nil
    artworkToken = nil
    artworkKey = nil
    artworkClearToken = nil
    lyricsProvider?.invalidate()
    lyricsProvider = nil
    lyrics = []
    lyricsQuery = nil
    lyricsFetchToken = nil
    lyricsTickToken = nil
    panel?.close()  // the bag entry holds a weak reference: with `panel = nil` it would never fire
    panel = nil
    lockMedia?.close()
    lockMedia = nil
    isScreenLocked = false
    lockSpaceToken = nil
    model = nil
    isOpen = false
  }

  public var settings: AnyView {
    AnyView(IslandSettingsView(model: model, module: self))
  }

  public var health: ModuleHealth {
    get async {
      MediaCenter.systemCommandsAvailable ? .ok : .degraded("MRMediaRemoteSendCommand unavailable")
    }
  }
}

// MARK: - Preferences and optional sources

extension IslandModule {

  func setHaloEnabled(_ value: Bool) {
    model?.haloEnabled = value
    try? context.settings.set(value, forKey: "haloEnabled", moduleID: Self.descriptor.id)
    panel?.refreshHalo()
  }

  func setShowCharging(_ value: Bool) {
    model?.showCharging = value
    try? context.settings.set(value, forKey: "showCharging", moduleID: Self.descriptor.id)
  }

  func setShowTrackChanges(_ value: Bool) {
    model?.showTrackChanges = value
    try? context.settings.set(value, forKey: "showTrackChanges", moduleID: Self.descriptor.id)
  }

  func setShelfEnabled(_ value: Bool) {
    guard let model, model.shelfEnabled != value else { return }
    model.shelfEnabled = value
    try? context.settings.set(value, forKey: "shelfEnabled", moduleID: Self.descriptor.id)
    if value {
      startShelf()
    } else {
      shelfMonitor?.invalidate()
      shelfMonitor = nil
      panel?.onDrop = nil
      panel?.onDragMove = nil
      model.isDragging = false
      model.dragOverAirDrop = false
    }
    update()
  }

  /// Turning on the artwork is the only point from which the Automation request starts.
  func setArtworkEnabled(_ value: Bool) {
    guard let model, model.artworkEnabled != value else { return }
    model.artworkEnabled = value
    try? context.settings.set(value, forKey: "artworkEnabled", moduleID: Self.descriptor.id)
    if value {
      startArtwork()
    } else {
      if let artworkToken { context.resources.cancel(artworkToken) }
      artworkToken = nil
      musicScript = nil
      artworkKey = nil
      setArtwork(nil, track: "")
      model.artworkDenied = false
    }
  }

  private func startArtwork() {
    musicScript = MusicScriptBridge()
    // Initial state: notifications arrive only at the next track change.
    if MusicScriptBridge.isMusicRunning { fetchMusicSnapshot(adoptTrack: true) }
  }

  /// An Apple Event to Music, off the main thread. `adoptTrack` uses the response
  /// also as the current track (at launch, when there is no notification yet).
  func fetchMusicSnapshot(adoptTrack: Bool) {
    guard let musicScript else { return }
    if let artworkToken { context.resources.cancel(artworkToken) }
    let task = Task { [weak self] in
      let result = await musicScript.snapshot()
      guard !Task.isCancelled else { return }
      self?.musicSnapshotArrived(result, adoptTrack: adoptTrack)
    }
    artworkToken = context.resources.addTask(task)
  }

  private func musicSnapshotArrived(_ result: MusicScriptResult, adoptTrack: Bool) {
    if let artworkToken { context.resources.cancel(artworkToken) }
    artworkToken = nil
    guard let model, model.artworkEnabled else { return }
    model.artworkDenied = result == .denied
    guard case .snapshot(let snapshot) = result else { return }
    if adoptTrack, model.media == nil {
      model.media = snapshot.nowPlaying(at: Date())
      artworkKey = Self.trackKey(snapshot.title, snapshot.album)
    }
    // Meanwhile the track may have changed: the artwork is valid only for its own.
    guard let media = model.media, media.bundleID == MediaSource.music.rawValue, media.title == snapshot.title
    else { return }
    setArtwork(snapshot.artwork.flatMap { NSImage(data: $0) }, track: Self.trackKey(snapshot.title, snapshot.album))
    // The position read from Music counts more than the one estimated from notifications.
    model.media?.position = snapshot.position
    model.media?.updatedAt = Date()
    updateLyrics()
  }

  static func trackKey(_ title: String, _ album: String) -> String { "\(title)\u{1F}\(album)" }
}

// MARK: - Shelf

extension IslandModule {

  private func startShelf() {
    panel?.onDragMove = { [weak self] point in self?.dragMoved(point) }
    panel?.onDrop = { [weak self] urls, point in self?.dropped(urls, at: point) ?? false }
    shelfMonitor = ShelfDragMonitor(
      resources: context.resources,
      hotZone: { [weak self] in IslandGeometry.hotZone(notch: self?.model?.notch.rect ?? .zero) },
      onEnter: { [weak self] in self?.setDragging(true) },
      onEnd: { [weak self] in self?.dragEnded() }
    )
  }

  /// A dragged file opens the island; at the end it stays open only if the pointer is over it.
  private func setDragging(_ dragging: Bool) {
    guard let model else { return }
    model.isDragging = dragging
    if dragging {
      isOpen = true
    } else {
      model.dragOverAirDrop = false
    }
    update()
  }

  private func dragMoved(_ point: CGPoint?) {
    guard let model, let panel else { return }
    guard let point else {
      setDragging(false)
      isOpen = false
      update()
      return
    }
    if !model.isDragging { setDragging(true) }
    let overAirDrop = model.showsShelf && IslandGeometry.isAirDropZone(point, in: panel.size)
    if overAirDrop != model.dragOverAirDrop { model.dragOverAirDrop = overAirDrop }
  }

  private func dragEnded() {
    guard let model, model.isDragging else { return }
    let inside = panel?.frame?.contains(NSEvent.mouseLocation) ?? false
    setDragging(false)
    if !inside {
      isOpen = false
      update()
    }
  }

  private func dropped(_ urls: [URL], at point: CGPoint) -> Bool {
    guard let model, let panel else { return false }
    let toAirDrop = IslandGeometry.isAirDropZone(point, in: panel.size)
    if toAirDrop {
      sendWithAirDrop(urls)
    } else {
      model.shelf = Shelf.adding(urls, to: model.shelf)
      saveShelf()
    }
    setDragging(false)
    return true
  }

  private func registerWidgets(model: IslandModel, actions: IslandActions) {
    IslandWidgets.register(model: model, actions: actions, context: context) { [weak self] urls in
      guard let self, let model = self.model, !urls.isEmpty else { return }
      model.shelf = Shelf.adding(urls, to: model.shelf)
      saveShelf()
      update()
    }
  }

  func removeFromShelf(_ id: UUID) {
    guard let model else { return }
    model.shelf.removeAll { $0.id == id }
    saveShelf()
    update()
  }

  func saveShelf() {
    guard let model else { return }
    try? context.settings.set(Shelf.bookmarks(for: model.shelf), forKey: "shelf", moduleID: Self.descriptor.id)
  }
}

// MARK: - Events

extension IslandModule {

  private func hoverChanged(_ inside: Bool) {
    guard let model else { return }
    isPeeking = inside && model.activation == .click
    prepareForClick(isPeeking && !isOpen)
    cancelTypingRetry()
    cancelHoverDelay()
    if inside {
      if model.activation == .hover { afterHoverDelay(model.openDelay) { $0.openOnHover() } }
    } else if model.board?.isBusy != true {
      // Editing the widgets keeps the island open.
      afterHoverDelay(isOpen ? model.closeDelay : 0) { $0.isOpen = false }
    }
    update()
  }

  private func tapped() {
    guard !isOpen else { return }
    isOpen = true
    update()
    prepareForClick(false)
  }

  private func powerChanged() {
    guard let model else { return }
    let old = model.power
    let new = PowerStatus.current()
    guard new != old else { return }
    model.power = new
    if new.isPluggedIn, !old.isPluggedIn, model.showCharging {
      show(.charging(percent: new.percent))
    }
    announceBattery(from: old, to: new)
  }

  /// The Now Playing comes from the app's shared reader (`MediaCenter`): the adapter if
  /// the app contains it, the notifications otherwise or after it dies. The subscription
  /// lives in the module's bag, so turning the island off lets the reader stop.
  private func startMedia() {
    guard let model else { return }
    MediaCenter.shared.subscribe(in: context.resources) { [weak self] playing in self?.mediaChanged(playing) }
    model.canSendCommands = MediaCenter.shared.canSendCommands
  }

  /// Seek in the track: the bar moves immediately, the confirmation comes from the backend.
  private func seek(to seconds: TimeInterval) {
    guard let model, var current = model.media, MediaCenter.shared.seek(to: seconds) else { return }
    current.position = seconds
    current.updatedAt = Date()
    model.media = current
  }

  private func mediaChanged(_ playing: NowPlaying?) {
    guard let model else { return }
    model.canSendCommands = MediaCenter.shared.canSendCommands
    let previousTitle = model.media?.title
    let wasPlaying = model.media?.isPlaying == true
    model.media = Self.withEstimatedPosition(playing, previous: model.media)
    if playing?.isPlaying == true {
      stopLinger()
    } else if wasPlaying {
      startLinger()
    }
    updateArtwork(for: playing)
    if playing?.title != previousTitle { refreshFavorite() }
    updateLyrics()
    lockMedia?.refresh(locked: isScreenLocked)
    if let playing, playing.isPlaying, playing.title != previousTitle, model.announcesTracks {
      show(.track(title: playing.title))
    } else {
      update()
    }
  }

  func update() {
    guard let model else { return }
    alignRestingActivity()
    if !isOpen { closePages() }
    let presentation = IslandGeometry.presentation(
      isOpen: isOpen, activity: model.activity, hasNotch: model.notch.isPhysical, showsLyrics: model.showsLyrics,
      peeking: isPeeking, inlineHUD: model.hudStyle == .inline,
      // Only the timed track change peeks: playing music rests as a `.track` activity too.
      peeksTracks: model.trackChangePeeks && activityToken != nil
    )
    model.presentation = presentation
    panel?.apply(presentation)
  }
}
