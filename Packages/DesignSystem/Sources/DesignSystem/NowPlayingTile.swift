// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MediaKit
import ModuleKit
import SwiftUI

/// Now Playing as on Swivora's Overview page (DESIGN.md §2.1.8): the cover on a
/// background tinted with its colour, title and artist, a progress line, the controls.
/// Shared by the Island module's widget and the Islands module's copy of it. A click on
/// the cover or the titles (anywhere when nothing plays) opens DockFix's player where
/// the host has room (`NowPlayingPlayer`), otherwise the app that plays (or Music).
/// Once nothing plays, the last track heard shows stopped, as DockFix's "Last Song".
public struct NowPlayingTile: View {
  private let media: NowPlaying?
  private let lastPlayed: NowPlaying?
  private let artwork: NSImage?
  private let canSendCommands: Bool
  private let size: WidgetSize
  private let send: @MainActor (MediaCommand) -> Void
  @Environment(\.showWidgetDetail) private var showDetail
  @Environment(\.widgetPresentation) private var presentation
  @Environment(\.nowPlayingShowsLevels) private var showsLevels
  @Environment(\.widgetCornerRadius) private var radius
  @Environment(\.nowPlayingGlass) private var glass
  @Environment(\.widgetBackgroundOpacity) private var backgroundOpacity
  @Environment(\.preferredMusicApp) private var musicApp
  @Environment(\.nowPlayingScrollsTitles) private var scrollsTitles
  @Environment(\.nowPlayingShowsProgress) private var showsProgress

  /// `artwork` is a cover already decoded; without one, the track's own artwork is used.
  /// `lastPlayed` shows while `media` is nil.
  public init(
    media: NowPlaying?, artwork: NSImage?, canSendCommands: Bool, size: WidgetSize, lastPlayed: NowPlaying? = nil,
    send: @escaping @MainActor (MediaCommand) -> Void
  ) {
    self.media = media
    self.lastPlayed = lastPlayed
    self.artwork = artwork
    self.canSendCommands = canSendCommands
    self.size = size
    self.send = send
  }

  public var body: some View {
    if let media {
      playing(media)
    } else if let lastPlayed {
      playing(lastPlayed.asLastPlayed)
    } else {
      opensPlayer {
        VStack(spacing: 4) {
          Image(systemName: "music.note").font(.system(size: isSmall ? 22 : 15, weight: .semibold))
          if !isSmall { Text("Nothing is playing.").font(.caption) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Nothing is playing."))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(WidgetSurface())
      }
    }
  }

  /// A plain button around the cover and the titles, never around the controls: a
  /// button inside another would leave the click to chance.
  private func opensPlayer(@ViewBuilder _ label: () -> some View) -> some View {
    Button(action: openPlayer) {
      label().contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(Text("Show Player"))
  }

  private func openPlayer() {
    if let showDetail {
      showDetail(AnyView(NowPlayingPlayer()))
    } else {
      AppOpener.open(
        bundleID: media?.bundleID
          ?? musicApp.bundleID(lastPlayed: lastPlayed?.bundleID, isInstalled: AppOpener.isInstalled))
    }
  }

  private func playing(_ media: NowPlaying) -> some View {
    let image = artwork ?? media.artwork.flatMap(NSImage.init(data:))
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    return Group {
      if isSmall {
        smallTile(media, image: image)
      } else if presentation == .ambient, size.rows == 1 {
        dockRow(media, image: image)
      } else {
        islandLayout(media, image: image)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background { background(image) }
    .clipShape(shape)
    .overlay(shape.strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
    .environment(\.colorScheme, .dark)
  }

  /// The cover's colour running into a darker shade, or, in the Glass style, the white
  /// the other widgets sit on.
  @ViewBuilder private func background(_ image: NSImage?) -> some View {
    if glass {
      Color.white.opacity(backgroundOpacity)
    } else {
      let tint = image.flatMap(ArtworkTint.color(of:)) ?? Color(red: 0.14, green: 0.3, blue: 0.78)
      LinearGradient(colors: [tint, tint.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
        .background(.black)
    }
  }

  private var isSmall: Bool { size.columns == 1 && size.rows == 1 }
  private var showsLastPlayed: Bool { media == nil && lastPlayed != nil }

  /// 1×1, as DockFix's 1-wide Now Playing: the cover, with the progress traced around
  /// it. A click opens the player.
  private func smallTile(_ media: NowPlaying, image: NSImage?) -> some View {
    let fraction = media.duration.flatMap { duration in media.position.map { $0 / max(duration, 1) } } ?? 0
    return opensPlayer {
      ZStack {
        cover(image).padding(10)
        LiveProgressRing(
          interval: media.progressInterval, fraction: fraction, cornerRadius: max(radius - 3, 0), lineWidth: 3
        )
        .padding(3)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: "\(media.title), \(media.artist)"))
    }
  }

  /// In Tsukumo's Dock, one icon tall, as DockFix's 2-wide Now Playing: the cover as
  /// tall as the tile, the title, the artist and the progress (or the sound levels)
  /// beside it. The controls are in the player a click opens.
  private func dockRow(_ media: NowPlaying, image: NSImage?) -> some View {
    opensPlayer {
      HStack(spacing: 9) {
        cover(image).frame(width: 52, height: 52)
        VStack(alignment: .leading, spacing: 3) {
          line(media.title, font: .system(size: 14, weight: .semibold))
          line(media.artist, font: .system(size: 12)).foregroundStyle(.white.opacity(0.7))
          if showsLastPlayed {
            Text("Last played").font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
          } else if showsLevels {
            LiveLevelBars(isPlaying: media.isPlaying).frame(width: 18, height: 11).padding(.top, 2)
          } else if showsProgress {
            progress(media).padding(.top, 3)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(12)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  /// One line of the Dock's row: sliding when too long, if chosen, else cut with "…".
  @ViewBuilder private func line(_ text: String, font: Font) -> some View {
    if scrollsTitles {
      MarqueeText(text, font: font)
    } else {
      Text(verbatim: text).font(font).lineLimit(1)
    }
  }

  private func islandLayout(_ media: NowPlaying, image: NSImage?) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      if size.rows > 1 {
        opensPlayer { cover(image).frame(width: 72, height: 72) }
        Spacer(minLength: 0)
        opensPlayer { titles(media).frame(maxWidth: .infinity, alignment: .leading) }
        progress(media)
        controls(media).frame(maxWidth: .infinity)
      } else {
        opensPlayer {
          HStack(alignment: .top, spacing: 8) {
            cover(image).frame(width: 34, height: 34)
            titles(media)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        Spacer(minLength: 0)
        progress(media)
        controls(media).frame(maxWidth: .infinity)
      }
    }
    .padding(10)
  }

  private func titles(_ media: NowPlaying) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(verbatim: media.title).font(.caption.weight(.semibold)).lineLimit(1)
      Text(verbatim: media.artist).font(.caption2).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
    }
  }

  @ViewBuilder private func progress(_ media: NowPlaying) -> some View {
    if let interval = media.progressInterval {
      LiveProgressBar(interval: interval, trackOpacity: 0.22).frame(height: 3)
    } else if let duration = media.duration, let position = media.position, duration > 0 {
      GeometryReader { proxy in
        Capsule().fill(.white.opacity(0.22))
          .overlay(alignment: .leading) {
            Capsule().fill(.white).frame(width: proxy.size.width * min(1, max(0, position / duration)))
          }
      }
      .frame(height: 3)
    }
  }

  @ViewBuilder private func cover(_ image: NSImage?) -> some View {
    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
    if let image {
      Image(nsImage: image).resizable().scaledToFill().clipShape(shape)
    } else {
      shape.fill(.white.opacity(0.15)).overlay(Image(systemName: "music.note").foregroundStyle(.white.opacity(0.7)))
    }
  }

  private func controls(_ media: NowPlaying) -> some View {
    HStack(spacing: 16) {
      control("backward.fill", label: "Previous") { send(.previous) }
      control(media.isPlaying ? "pause.fill" : "play.fill", label: media.isPlaying ? "Pause" : "Play") {
        send(.togglePlayPause)
      }
      control("forward.fill", label: "Next") { send(.next) }
    }
    .disabled(!canSendCommands)
  }

  private func control(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 24, height: 18)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(label))
  }
}

/// A cover's average colour, kept dark enough for white text. Cached per image.
@MainActor
public enum ArtworkTint {
  private static let cache = NSCache<NSImage, NSColor>()
  private static let side = 8

  public static func color(of image: NSImage) -> Color? {
    if let cached = cache.object(forKey: image) { return Color(nsColor: cached) }
    guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.interpolationQuality = .medium
      context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
      return true
    }
    guard drawn else { return nil }
    var sums = [0.0, 0.0, 0.0]
    for index in stride(from: 0, to: pixels.count, by: 4) {
      for channel in 0..<3 { sums[channel] += Double(pixels[index + channel]) }
    }
    let count = Double(side * side) * 255
    let average = NSColor(srgbRed: sums[0] / count, green: sums[1] / count, blue: sums[2] / count, alpha: 1)
    var hue: CGFloat = 0
    var saturation: CGFloat = 0
    var brightness: CGFloat = 0
    var alpha: CGFloat = 0
    average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
    let tint = NSColor(
      hue: hue, saturation: min(1, saturation * 1.2), brightness: min(max(brightness, 0.3), 0.6), alpha: 1)
    cache.setObject(tint, forKey: image)
    return Color(nsColor: tint)
  }
}
