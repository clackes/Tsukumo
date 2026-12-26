// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MediaKit
import ModuleKit
import SwiftUI

/// Where a track is and how its times read. Pure, so it is tested.
enum NowPlayingClock {
  /// Seconds from the track's start at `now`: the position reported at `updatedAt`, plus
  /// the time since while it plays, within the track.
  static func elapsed(_ media: NowPlaying, at now: Date) -> TimeInterval? {
    guard let position = media.position else { return nil }
    let moved = media.isPlaying ? max(0, now.timeIntervalSince(media.updatedAt)) : 0
    let elapsed = position + moved
    guard let duration = media.duration, duration > 0 else { return max(0, elapsed) }
    return min(max(0, elapsed), duration)
  }

  /// "3:07", "1:02:05": minutes and seconds, hours when there are any.
  static func text(_ seconds: TimeInterval) -> String {
    let total = Int(seconds.rounded(.down))
    let hours = total / 3600
    let minutes = total % 3600 / 60
    let rest = total % 60
    return hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
  }
}

/// DockFix's player, opened by a click on Now Playing's cover or titles (DESIGN.md
/// §2.1.8) where the widget's host has room (`showWidgetDetail`): the cover large on a
/// background in its colour, title, artist and album, the time gone and left, the
/// controls and the app that plays; the last track heard, stopped, once nothing plays;
/// "Nothing Playing" with Open Music before anything played. It
/// reads the app's shared reader and keeps it running while on screen: in an island it
/// takes the place of the tile that was listening.
public struct NowPlayingPlayer: View {
  @State private var bag: ResourceBag?
  @State private var cover: NSImage?

  public init() {}

  public var body: some View {
    let center = MediaCenter.shared
    NowPlayingPlayerContent(
      media: center.nowPlaying ?? center.lastPlayed?.asLastPlayed, cover: cover,
      canSendCommands: center.canSendCommands
    ) { center.send($0) }
    .onAppear {
      let bag = ResourceBag()
      self.bag = bag
      center.subscribe(in: bag) { _ in }
    }
    .onDisappear {
      bag?.cancelAll()
      bag = nil
    }
    // Decoded once per cover, not at every redraw.
    .onChange(of: (center.nowPlaying ?? center.lastPlayed)?.artwork, initial: true) { _, data in
      cover = data.flatMap(NSImage.init(data:))
    }
  }
}

/// The player for given values, so it can be drawn without a reader.
struct NowPlayingPlayerContent: View {
  let media: NowPlaying?
  let cover: NSImage?
  let canSendCommands: Bool
  let send: @MainActor (MediaCommand) -> Void
  @Environment(\.widgetDetailIsWide) private var isWide
  @Environment(\.preferredMusicApp) private var musicApp

  var body: some View {
    if let media {
      playing(media)
    } else {
      idle
    }
  }

  // MARK: Idle

  private var idle: some View {
    let bundleID = musicApp.bundleID(lastPlayed: nil, isInstalled: AppOpener.isInstalled)
    let name = AppOpener.app(bundleID: bundleID)?.name ?? "Music"
    return VStack(spacing: 8) {
      Image(systemName: "music.note").font(.system(size: 26, weight: .semibold)).foregroundStyle(.secondary)
      Text("Nothing Playing").font(.headline)
      Text("Play something in \(name).").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
      Button {
        AppOpener.open(bundleID: bundleID)
      } label: {
        Text("Open \(name)")
          .font(.system(size: 11, weight: .semibold))
          .padding(.horizontal, 14)
          .frame(height: 26)
          .background(.white.opacity(0.14), in: Capsule())
      }
      .buttonStyle(.plain)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .environment(\.colorScheme, .dark)
  }

  // MARK: Playing

  private func playing(_ media: NowPlaying) -> some View {
    let tint = cover.flatMap(ArtworkTint.color(of:)) ?? Color(red: 0.14, green: 0.3, blue: 0.78)
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    return Group {
      if isWide {
        HStack(alignment: .top, spacing: 14) {
          coverView.frame(width: 150, height: 150)
          VStack(alignment: .leading, spacing: 8) {
            titles(media, alignment: .leading)
            Spacer(minLength: 0)
            progress(media)
            controls(media)
            source(media)
          }
        }
      } else {
        VStack(spacing: 10) {
          coverView.aspectRatio(1, contentMode: .fit).frame(maxWidth: 150)
          titles(media, alignment: .center)
          progress(media)
          controls(media)
          Spacer(minLength: 0)
          source(media)
        }
      }
    }
    .padding(12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(LinearGradient(colors: [tint, tint.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
    .background(.black)
    .clipShape(shape)
    .overlay(shape.strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
    .overlay(alignment: .topTrailing) { fullScreenButton.padding(8) }
    .environment(\.colorScheme, .dark)
  }

  /// Opens the full-screen player (Space plays and pauses, Esc closes).
  private var fullScreenButton: some View {
    Button {
      NowPlayingFullScreen.shared.open(musicApp: musicApp)
    } label: {
      Image(systemName: "arrow.up.left.and.arrow.down.right")
        .font(.system(size: 8, weight: .bold))
        .frame(width: 18, height: 18)
        .background(.white.opacity(0.2), in: Circle())
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text("Full Screen"))
    .help(Text("Full Screen"))
  }

  @ViewBuilder private var coverView: some View {
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    if let cover {
      Image(nsImage: cover).resizable().scaledToFill().clipShape(shape).shadow(radius: 8, y: 4)
    } else {
      shape.fill(.white.opacity(0.15))
        .overlay(Image(systemName: "music.note").font(.system(size: 30)).foregroundStyle(.white.opacity(0.7)))
    }
  }

  private func titles(_ media: NowPlaying, alignment: HorizontalAlignment) -> some View {
    let textAlignment: TextAlignment = alignment == .center ? .center : .leading
    return VStack(alignment: alignment, spacing: 2) {
      Text(verbatim: media.title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
      Text(verbatim: media.artist).font(.system(size: 11)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
      if !media.album.isEmpty {
        Text(verbatim: media.album).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
      }
    }
    .multilineTextAlignment(textAlignment)
    .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
  }

  @ViewBuilder private func progress(_ media: NowPlaying) -> some View {
    if let duration = media.duration, duration > 0, media.position != nil {
      VStack(spacing: 3) {
        if let interval = media.progressInterval {
          LiveProgressBar(interval: interval, trackOpacity: 0.22).frame(height: 4)
        } else {
          let fraction = (NowPlayingClock.elapsed(media, at: .now) ?? 0) / duration
          Capsule().fill(.white.opacity(0.22))
            .overlay(alignment: .leading) {
              GeometryReader { proxy in Capsule().fill(.white).frame(width: proxy.size.width * fraction) }
            }
            .frame(height: 4)
        }
        // The times change once a second, and only while it plays.
        TimelineView(.periodic(from: .now, by: media.isPlaying ? 1 : 3600)) { context in
          let elapsed = NowPlayingClock.elapsed(media, at: context.date) ?? 0
          HStack {
            Text(verbatim: NowPlayingClock.text(elapsed))
            Spacer(minLength: 0)
            Text(verbatim: "-" + NowPlayingClock.text(max(0, duration - elapsed)))
          }
          .font(.system(size: 9, weight: .medium).monospacedDigit())
          .foregroundStyle(.white.opacity(0.7))
        }
      }
    }
  }

  private func controls(_ media: NowPlaying) -> some View {
    HStack(spacing: 22) {
      control("backward.fill", size: 15, label: "Previous") { send(.previous) }
      control(media.isPlaying ? "pause.fill" : "play.fill", size: 20, label: media.isPlaying ? "Pause" : "Play") {
        send(.togglePlayPause)
      }
      .frame(width: 40, height: 40)
      .background(.white.opacity(0.18), in: Circle())
      control("forward.fill", size: 15, label: "Next") { send(.next) }
    }
    .frame(maxWidth: .infinity)
    .disabled(!canSendCommands)
    // NotchNook's output picker: the Mac's outputs in a menu, read when it opens.
    .overlay(alignment: .trailing) {
      control("airplayaudio", size: 13, label: "Output") { AudioOutputMenu.show() }
        .foregroundStyle(.white.opacity(0.8))
        .help(Text("Output"))
    }
  }

  private func control(_ symbol: String, size: CGFloat, label: LocalizedStringKey, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: size, weight: .semibold)).frame(width: 30, height: 30)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(label))
  }

  /// The app that plays, to bring it forward ("Open Spotify ↗").
  @ViewBuilder private func source(_ media: NowPlaying) -> some View {
    if let app = AppOpener.app(bundleID: media.bundleID) {
      Button {
        AppOpener.open(bundleID: media.bundleID)
      } label: {
        HStack(spacing: 5) {
          Image(nsImage: app.icon).resizable().frame(width: 14, height: 14)
          Text("Open \(app.name)").lineLimit(1)
          Image(systemName: "arrow.up.right").font(.system(size: 8, weight: .bold))
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.white.opacity(0.85))
      }
      .buttonStyle(.plain)
    }
  }
}

/// The app behind a bundle identifier: its name and icon, and opening it (which brings it
/// forward; it never starts playback).
@MainActor
enum AppOpener {
  static let music = "com.apple.Music"

  static func app(bundleID: String) -> (name: String, icon: NSImage)? {
    guard !bundleID.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
      return nil
    }
    let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    return (name, NSWorkspace.shared.icon(forFile: url.path))
  }

  static func isInstalled(_ bundleID: String) -> Bool {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
  }

  static func open(bundleID: String) {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
  }
}
