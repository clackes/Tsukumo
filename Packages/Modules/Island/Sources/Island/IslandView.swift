// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import MediaKit
import ModuleKit
import Observation
import SwiftUI

/// Observable state of the island. It exists only between `start()` and `stop()`.
@MainActor
@Observable
public final class IslandModel {
  var presentation: IslandPresentation = .collapsed
  var activity: IslandActivity?
  var media: NowPlaying?
  var power = PowerStatus()
  var notch = NotchMetrics(rect: .zero, isPhysical: false)
  var screenFrame: CGRect = .zero
  var canSendCommands = false
  var shelf: [ShelfItem] = []
  /// A dragged file is over the island or in the hot zone.
  var isDragging = false
  var dragOverAirDrop = false
  var airDropStatus = AirDropStatus.idle
  var nextEvent: UpcomingEvent?
  var upcomingEvents: [UpcomingEvent] = []  // Up Next widget: the coming events and today's count
  var eventsToday = 0
  /// Track among Music's favorites; `nil` if unknown (other apps, no permission).
  var isFavorite: Bool?
  /// Artwork of the current track, when the backend provides it.
  var artwork: NSImage? {
    didSet { if artwork !== oldValue { onArtworkChange?() } }
  }
  /// Notifies the lock screen background, which is not a SwiftUI view.
  @ObservationIgnored var onArtworkChange: (() -> Void)?
  /// Identity of the shown artwork: the track it belongs to. Cover views animate only when it changes,
  /// not when a sharper copy of the same artwork arrives.
  var artworkID = ""
  var artworkDenied = false
  var calendarAccess: CalendarAccess = .notDetermined

  public internal(set) var activation: IslandActivation = .hover
  /// "Don't open while typing": the hover waits until the keys have been still a moment.
  public internal(set) var waitsForTyping = true
  /// A trackpad tap when the island opens on hover (off by default, as before).
  public internal(set) var opensWithHaptic = false
  public internal(set) var lyricsEnabled = false
  /// Line of text to show now, if the track has synchronized lyrics.
  var lyricLine: String?
  /// All the synchronized lyrics and the current line, for the lock screen.
  var lyricLines: [String] = []
  var lyricIndex: Int?

  var showsLyrics: Bool { lyricsEnabled && lyricLine != nil && media?.isPlaying == true }
  public internal(set) var showCharging = true
  public internal(set) var showTrackChanges = true
  /// The track change as a card under the notch (cover, title, artist) instead of beside it.
  public internal(set) var trackChangePeeks = false
  /// Seconds paused music stays in the closed notch (NotchNook's idle timeout), and
  /// whether it is staying now.
  public internal(set) var idleTimeout = 10.0
  var musicLingers = false
  /// The music leaves the closed notch while the app playing it is in front
  /// (NotchNook's option, off by default); `frontAppID` is that app's bundle id.
  public internal(set) var hidesMusicInFront = false
  /// Out of sight while a full-screen app is in front (NotchNook's option, off).
  public internal(set) var hidesInFullScreen = false
  var frontAppID: String?
  /// Seconds before the island opens on hover, and before it closes once the pointer
  /// has left (`IslandHoverDelays`).
  public internal(set) var openDelay = 0.0
  public internal(set) var closeDelay = 0.0
  /// A horizontal swipe on the closed island changes track (NotchNook's default: on),
  /// the other way round when inverted.
  public internal(set) var swipeChangesTrack = true
  public internal(set) var invertsTrackSwipe = false
  public internal(set) var shelfEnabled = true
  public internal(set) var calendarEnabled = false
  /// Minutes before an event the island announces it, and only meetings with a link
  /// (NotchNook's countdown and its "only meetings" switch).
  public internal(set) var eventLeadMinutes = 5
  public internal(set) var eventsNeedLink = false
  /// Points added to the open island and the closed notch (`IslandSizeOffsets`).
  var sizeOffsets = IslandSizeOffsets.zero
  public internal(set) var artworkEnabled = false
  public internal(set) var haloEnabled = false
  /// What the island is made of outside the notch's line (IslandLookSection.swift).
  var look = IslandLook.notch
  /// NotchNook's animation speed (IslandAnimationSpeed.swift).
  var animationSpeed = IslandAnimationSpeed.standard
  /// Wave, colored bars or still symbol next to the artwork while playing.
  public internal(set) var playbackIndicator: IslandPlaybackIndicator = .waveform
  /// The copy of the picture shown with `.picture` (IslandPicture.swift).
  public internal(set) var playbackPicture: String?
  /// The Shelf's files in the closed notch while nothing else is there (IslandShelfActivity.swift).
  public internal(set) var shelfActivityEnabled = false
  /// Browser downloads beside the closed notch (IslandDownloads.swift), and those under way.
  public internal(set) var downloadActivityEnabled = false
  /// Ring, file icon or bar (IslandDownloadStyle.swift).
  var downloadStyle = IslandDownloadStyle.ring
  /// NotchNook's Pocket (IslandPocket.swift): on, and how wide a shake opens it (0...2).
  public internal(set) var pocketEnabled = false
  var pocketSensitivity = 1.0
  var download: DownloadSummary?
  public internal(set) var lockEnabled = true
  public internal(set) var lockScreenEnabled = false
  /// Music and lyrics on the lock screen (private SkyLight: opt-in).
  public internal(set) var lockMediaEnabled = false
  /// Synchronized lyrics in a card to the right of the lock screen player.
  public internal(set) var lockLyricsEnabled = false
  /// Full-screen blurred artwork behind the player, like a screensaver.
  public internal(set) var lockBackdropEnabled = false
  /// Independent of the lyrics in the island: the lock screen player is enough.
  var showsLockLyrics: Bool { lockMediaEnabled && lockLyricsEnabled }
  /// Lyrics needed by the island, the lock screen or both: only then may LRCLIB be asked (§3.6).
  var needsLyrics: Bool { lyricsEnabled || showsLockLyrics }
  /// The HUD under the notch or in its line (`IslandHUDStyle`).
  public internal(set) var hudStyle = IslandHUDStyle.row
  public internal(set) var hudEnabled = false
  /// Permissions the HUD needs, reread when the Settings page is visible.
  public internal(set) var hudAccessibility = false
  public internal(set) var hudInputMonitoring = false
  /// macOS did not create the keys tap: permission missing or not yet effective.
  public internal(set) var hudTapFailed = false

  var showsShelf: Bool { shelfEnabled && (isDragging || !shelf.isEmpty) }

  /// Widgets of the open island, after the player page (DESIGN.md §2.1.2).
  @ObservationIgnored var catalog: WidgetCatalog?
  /// The widgets' look, shared with the dock and the edge islands.
  @ObservationIgnored var widgetLook: SharedWidgetLook?
  var board: WidgetBoardModel?
  var showsWidgets = false
  /// The open island's content is there, unseen, under a pointer that may click.
  var isPrepared = false

  /// Home (player) is page 0, the board's pages follow. `false` at the ends.
  func turnPage(_ delta: Int) -> Bool {
    guard let board else { return false }
    let current = showsWidgets ? board.currentPage + 1 : 0
    let target = min(max(current + delta, 0), board.grid.pages.count)
    guard target != current else { return false }
    showsWidgets = target > 0
    if target > 0 { board.page = target - 1 }
    return true
  }

  /// Height of the optional parts of the open island: player, next event and files.
  var extraHeight: CGFloat {
    if showsWidgets { return IslandWidgetsPage.extraHeight }
    return (media == nil ? 0 : IslandGeometry.playerExtraHeight)
      + (nextEvent == nil ? 0 : IslandGeometry.eventRowHeight) + (showsShelf ? IslandGeometry.shelfHeight : 0)
  }

  func size(for presentation: IslandPresentation) -> CGSize {
    IslandGeometry.frame(
      for: presentation, notch: notch.rect, screenFrame: screenFrame, extraHeight: extraHeight, offsets: sizeOffsets
    ).size
  }
}

/// How the island opens.
public enum IslandActivation: String, Codable, Sendable, CaseIterable {
  case hover, click
}

/// Actions the view hands back to the module.
struct IslandActions {
  var tap: @MainActor () -> Void
  var send: @MainActor (MediaCommand) -> Void
  var removeFromShelf: @MainActor (UUID) -> Void
  var airDropAll: @MainActor () -> Void
  /// Seek to a position in the track (time bar).
  var seek: @MainActor (TimeInterval) -> Void = { _ in }
  /// Player heart: adds or removes the track from Music's favorites.
  var toggleFavorite: @MainActor () -> Void = {}
  /// A button on an alert's card: the alert's id and the button's.
  var respond: @MainActor (UUID, String) -> Void = { _, _ in }
  /// A page chosen in the open island's capsule: 0 is the player.
  var showPage: @MainActor (Int) -> Void = { _ in }
}

/// Panel content: always fills the frame, which matches the shape.
struct IslandView: View {
  let model: IslandModel
  let actions: IslandActions

  var body: some View {
    GeometryReader { proxy in
      // Same rounding in every state and at every morph frame.
      let shape = IslandShape(
        shoulder: IslandGeometry.shoulderRadius,
        bottomRadius: IslandGeometry.cornerRadius(
          height: proxy.size.height, notchHeight: model.notch.rect.height, corners: model.look.corners)
      )
      ZStack(alignment: .top) {
        IslandBody(
          shape: shape, height: proxy.size.height, notch: model.notch, presentation: model.presentation,
          look: model.look)
        content
        expandedContent
      }
      .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
      .clipShape(shape)
      .contentShape(Rectangle())
      .onTapGesture { actions.tap() }
    }
    .animation(model.animationSpeed.contentAnimation, value: model.presentation)
    .animation(model.animationSpeed.contentAnimation, value: model.extraHeight)
    .animation(.easeOut(duration: 0.25), value: model.lyricLine)
    .animation(.easeOut(duration: 0.18), value: model.activity)
    .environment(\.colorScheme, .dark)
  }

  /// Usable content width: the frame minus the two top fillets.
  private func bodyWidth(for presentation: IslandPresentation) -> CGFloat {
    max(model.size(for: presentation).width - IslandGeometry.shoulderRadius * 2, 0)
  }

  @ViewBuilder private var content: some View {
    switch model.presentation {
    case .collapsed, .peek, .expanded:
      EmptyView()
    case .compact:
      if let activity = model.activity {
        IslandCompactView(
          activity: activity, notchWidth: model.notch.rect.width, artwork: model.artwork,
          indicator: model.playbackIndicator, isPlaying: model.media?.isPlaying ?? true,
          picture: model.playbackPicture, downloadStyle: model.downloadStyle
        )
        .frame(width: bodyWidth(for: .compact), height: model.notch.rect.height)
        .fixedSize()
        .transition(.blurReplace)
      }
    case .lock:
      if case .lock(let isLocked) = model.activity {
        // The lock sits on the left side, attached to the notch.
        IslandLockGlyph(isLocked: isLocked)
          .frame(width: IslandGeometry.lockEarWidth, height: model.notch.rect.height)
          .frame(width: bodyWidth(for: .lock), alignment: .leading)
          .fixedSize()
          .transition(.opacity.combined(with: .scale(0.6, anchor: .trailing)))
      }
    case .lyrics:
      VStack(spacing: 0) {
        Color.clear.frame(height: model.notch.rect.height)
        Text(verbatim: model.lyricLine ?? "")
          .font(.system(size: 12.5, weight: .medium))
          .foregroundStyle(.white.opacity(0.92))
          .lineLimit(1)
          .truncationMode(.tail)
          .padding(.horizontal, TsukumoTokens.Spacing.md)
          .frame(maxWidth: .infinity)
          .frame(height: IslandGeometry.lyricsRowHeight - 4, alignment: .top)
          // Each row replaces the previous one coming into focus.
          .id(model.lyricLine)
          .transition(.blurReplace)
      }
      .frame(width: bodyWidth(for: .lyrics))
      .fixedSize()
      .transition(.opacity)
    case .alertCard:
      if case .alert(let alert) = model.activity {
        IslandAlertCard(alert: alert, notchHeight: model.notch.rect.height) { actions.respond(alert.id, $0) }
          .frame(width: bodyWidth(for: .alertCard))
          .fixedSize()
          .transition(.blurReplace)
      }
    case .trackPeek:
      IslandTrackPeekRow(media: model.media, artwork: model.artwork, notchHeight: model.notch.rect.height)
        .frame(width: bodyWidth(for: .trackPeek))
        .fixedSize()
        .transition(.blurReplace)
    case .hud:
      if case .hud(let kind, let level, let muted) = model.activity {
        IslandHUDRow(kind: kind, level: level, muted: muted, notchHeight: model.notch.rect.height)
          .frame(width: bodyWidth(for: .hud))
          .fixedSize()
          .transition(.opacity)
      }
    }
  }

  /// The open island. Prepared, it waits unseen and enters as its own transition would.
  @ViewBuilder private var expandedContent: some View {
    let isShown = model.presentation == .expanded
    if isShown || model.isPrepared {
      Group {
        if model.showsWidgets, let board = model.board, let catalog = model.catalog {
          IslandWidgetsPage(model: model, board: board, catalog: catalog, look: model.widgetLook)
        } else {
          IslandExpandedView(model: model, actions: actions)
        }
      }
      .frame(width: bodyWidth(for: .expanded), height: model.size(for: .expanded).height)
      .overlay(alignment: .topLeading) { IslandPageCapsule.band(model: model, showPage: actions.showPage) }
      .fixedSize()
      .blur(radius: isShown ? 0 : 10)
      .scaleEffect(isShown ? 1 : 0.85, anchor: .top)
      .opacity(isShown ? 1 : 0)
      .allowsHitTesting(isShown)
      .accessibilityHidden(!isShown)
      // The content enters coming into focus and growing from the notch.
      .transition(.blurReplace.combined(with: .scale(0.9, anchor: .top)))
    }
  }
}

private struct IslandExpandedView: View {
  let model: IslandModel
  let actions: IslandActions

  var body: some View {
    VStack(spacing: 0) {
      if let media = model.media {
        // With a track the notch band stays free and below it is the player.
        Color.clear.frame(height: model.notch.rect.height)
        IslandPlayerView(model: model, actions: actions, media: media)
          .padding(.horizontal, TsukumoTokens.Spacing.xl)
          .padding(.top, 4)
          .frame(
            height: model.sizeOffsets.bodyHeight + IslandGeometry.playerExtraHeight, alignment: .top)
      } else {
        idleHeader
        Text("Nothing playing")
          .font(.system(size: 13))
          .foregroundStyle(.secondary)
          .frame(height: model.sizeOffsets.bodyHeight)
      }

      if let event = model.nextEvent {
        IslandEventRow(event: event)
          .transition(.opacity)
      }
      if model.showsShelf {
        IslandShelfView(model: model, actions: actions)
          .transition(.opacity)
      }
    }
    .foregroundStyle(.white)
  }

  /// Without a track: in the notch band, symbol on the left and battery on the right.
  private var idleHeader: some View {
    HStack(spacing: 0) {
      Image(systemName: "music.note")
        .foregroundStyle(.secondary)
        .opacity(model.pageCount > 1 ? 0 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
      Color.clear.frame(width: model.notch.rect.width)
      battery.frame(maxWidth: .infinity, alignment: .trailing)
    }
    .font(.system(size: 11, weight: .medium))
    .padding(.horizontal, TsukumoTokens.Spacing.lg)
    .frame(height: model.notch.rect.height)
  }

  private var battery: some View {
    HStack(spacing: 4) {
      if let percent = model.power.percent {
        Text(verbatim: "\(percent)%").monospacedDigit()
      }
      Image(systemName: model.power.symbol)
        .foregroundStyle(model.power.tint)
    }
    .accessibilityElement(children: .combine)
  }
}

/// Next event with the time and, if there is a meeting link, the button to join.
private struct IslandEventRow: View {
  let event: UpcomingEvent

  var body: some View {
    HStack(spacing: TsukumoTokens.Spacing.sm) {
      Image(systemName: "calendar").foregroundStyle(.red)
      Text(verbatim: event.title).lineLimit(1)
      Text(event.start, format: timeFormat).foregroundStyle(.secondary).monospacedDigit()
      Spacer(minLength: TsukumoTokens.Spacing.sm)
      if let url = event.joinURL {
        Button {
          NSWorkspace.shared.open(url)
        } label: {
          Text("Join")
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(.green))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
      }
    }
    .font(.system(size: 12))
    .foregroundStyle(.white)
    .padding(.horizontal, TsukumoTokens.Spacing.lg)
    .frame(height: IslandGeometry.eventRowHeight)
  }

  private var timeFormat: Date.FormatStyle {
    Calendar.current.isDateInToday(event.start)
      ? .dateTime.hour().minute() : .dateTime.weekday(.abbreviated).hour().minute()
  }
}

/// App icons are looked up once per bundle ID: `body` runs on every
/// track update and `urlForApplication` + `icon(forFile:)` touch the disk.
@MainActor
enum PlayerIconCache {
  private static var icons: [String: NSImage?] = [:]

  static func icon(for bundleID: String) -> NSImage? {
    if let cached = icons[bundleID] { return cached }
    let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
      .map { NSWorkspace.shared.icon(forFile: $0.path) }
    icons[bundleID] = icon
    return icon
  }
}
