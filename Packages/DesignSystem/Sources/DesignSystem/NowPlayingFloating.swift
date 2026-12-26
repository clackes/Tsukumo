// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MediaKit
import ModuleKit
import SwiftUI

/// The floating player's two shapes, as DockFix's: "Pill is wide and slim. Card stands
/// upright, with a large cover."
public enum NowPlayingFloatingLayout: String, Codable, CaseIterable, Sendable {
  case pill, card

  /// The window's size for the shape.
  public var size: CGSize {
    switch self {
    case .pill: CGSize(width: 320, height: 64)
    case .card: CGSize(width: 220, height: 340)
    }
  }
}

/// Now Playing in a window of its own over every app (DockFix's floating player): it
/// reads the app's shared reader and keeps it running while on screen; the last track
/// heard shows stopped once nothing plays. `onClose` is its close button.
public struct NowPlayingFloatingPlayer: View {
  private let layout: NowPlayingFloatingLayout
  private let onClose: () -> Void
  @State private var bag: ResourceBag?
  @State private var cover: NSImage?

  public init(layout: NowPlayingFloatingLayout, onClose: @escaping () -> Void) {
    self.layout = layout
    self.onClose = onClose
  }

  public var body: some View {
    let center = MediaCenter.shared
    NowPlayingFloatingContent(
      layout: layout, media: center.nowPlaying ?? center.lastPlayed?.asLastPlayed, cover: cover,
      canSendCommands: center.canSendCommands, send: { center.send($0) }, onClose: onClose
    )
    .onAppear {
      let bag = ResourceBag()
      self.bag = bag
      center.subscribe(in: bag) { _ in }
    }
    .onDisappear {
      bag?.cancelAll()
      bag = nil
    }
    .onChange(of: (center.nowPlaying ?? center.lastPlayed)?.artwork, initial: true) { _, data in
      cover = data.flatMap(NSImage.init(data:))
    }
  }
}

/// The floating player for given values, so it can be drawn without a reader.
struct NowPlayingFloatingContent: View {
  let layout: NowPlayingFloatingLayout
  let media: NowPlaying?
  let cover: NSImage?
  let canSendCommands: Bool
  let send: @MainActor (MediaCommand) -> Void
  let onClose: () -> Void
  @Environment(\.preferredMusicApp) private var musicApp
  @State private var isHovered = false

  var body: some View {
    Group {
      switch layout {
      case .pill:
        pill
      case .card:
        // The player's narrow layout; on black while nothing played yet.
        NowPlayingPlayerContent(media: media, cover: cover, canSendCommands: canSendCommands, send: send)
          .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
          .overlay(alignment: .topLeading) { closeButton.padding(8) }
      }
    }
    .frame(width: layout.size.width, height: layout.size.height)
    .onHover { isHovered = $0 }
    .environment(\.colorScheme, .dark)
  }

  // MARK: Pill

  private var pill: some View {
    let tint = cover.flatMap(ArtworkTint.color(of:)) ?? Color(red: 0.14, green: 0.3, blue: 0.78)
    let shape = Capsule()
    return HStack(spacing: 10) {
      thumbnail.frame(width: 44, height: 44)
      if let media {
        pillTitles(media)
        pillControls(media)
      } else {
        pillIdle
      }
      closeButton
    }
    .padding(.leading, 10)
    .padding(.trailing, 14)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(
      media == nil
        ? AnyShapeStyle(.black.opacity(0.85))
        : AnyShapeStyle(LinearGradient(colors: [tint, tint.opacity(0.55)], startPoint: .leading, endPoint: .trailing))
    )
    .background(.black)
    .clipShape(shape)
    .overlay(shape.strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
  }

  @ViewBuilder private var thumbnail: some View {
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    if let cover {
      Image(nsImage: cover).resizable().scaledToFill().clipShape(shape)
    } else {
      shape.fill(.white.opacity(0.15))
        .overlay(Image(systemName: "music.note").font(.system(size: 16)).foregroundStyle(.white.opacity(0.7)))
    }
  }

  private func pillTitles(_ media: NowPlaying) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(verbatim: media.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
      Text(verbatim: media.artist).font(.system(size: 10)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
      if let interval = media.progressInterval {
        LiveProgressBar(interval: interval, trackOpacity: 0.22).frame(height: 3).padding(.top, 2)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func pillControls(_ media: NowPlaying) -> some View {
    HStack(spacing: 2) {
      control("backward.fill", size: 11, label: "Previous") { send(.previous) }
      control(media.isPlaying ? "pause.fill" : "play.fill", size: 15, label: media.isPlaying ? "Pause" : "Play") {
        send(.togglePlayPause)
      }
      control("forward.fill", size: 11, label: "Next") { send(.next) }
    }
    .disabled(!canSendCommands)
  }

  private var pillIdle: some View {
    let bundleID = musicApp.bundleID(lastPlayed: nil, isInstalled: AppOpener.isInstalled)
    let name = AppOpener.app(bundleID: bundleID)?.name ?? "Music"
    return HStack(spacing: 8) {
      Text("Nothing Playing").font(.system(size: 12, weight: .semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
      Button {
        AppOpener.open(bundleID: bundleID)
      } label: {
        Text("Open \(name)")
          .font(.system(size: 10, weight: .semibold))
          .padding(.horizontal, 10)
          .frame(height: 22)
          .background(.white.opacity(0.14), in: Capsule())
      }
      .buttonStyle(.plain)
    }
  }

  // MARK: Buttons

  /// Shown while the pointer is over the player, as a picture-in-picture window's.
  private var closeButton: some View {
    Button(action: onClose) {
      Image(systemName: "xmark")
        .font(.system(size: 8, weight: .bold))
        .frame(width: 18, height: 18)
        .background(.white.opacity(0.2), in: Circle())
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text("Close"))
    .help(Text("Close"))
    .opacity(isHovered ? 1 : 0)
    .allowsHitTesting(isHovered)
  }

  private func control(_ symbol: String, size: CGFloat, label: LocalizedStringKey, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: size, weight: .semibold)).frame(width: 26, height: 26)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(label))
  }
}
