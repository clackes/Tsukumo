// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MediaKit
import ModuleKit
import SwiftUI

/// What a key does in the full-screen player. Pure, so it is tested.
enum NowPlayingFullScreenKey: Equatable {
  case close, command(MediaCommand)

  /// Esc closes, Space plays and pauses, the arrows skip.
  static func action(keyCode: UInt16) -> NowPlayingFullScreenKey? {
    switch keyCode {
    case 53: .close
    case 49: .command(.togglePlayPause)
    case 123: .command(.previous)
    case 124: .command(.next)
    default: nil
    }
  }
}

/// The full-screen player: the cover large over a background in its colour, title,
/// artist and album, the time bar, the controls. No song lyrics: they need the network.
/// It reads the app's shared reader and keeps it running while on screen.
public struct NowPlayingFullScreenPlayer: View {
  private let onClose: () -> Void
  @State private var bag: ResourceBag?
  @State private var cover: NSImage?

  public init(onClose: @escaping () -> Void) { self.onClose = onClose }

  public var body: some View {
    let center = MediaCenter.shared
    NowPlayingFullScreenContent(
      media: center.nowPlaying ?? center.lastPlayed?.asLastPlayed, cover: cover,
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

/// The full-screen player for given values, so it can be drawn without a reader.
struct NowPlayingFullScreenContent: View {
  let media: NowPlaying?
  let cover: NSImage?
  let canSendCommands: Bool
  let send: @MainActor (MediaCommand) -> Void
  let onClose: () -> Void
  @Environment(\.preferredMusicApp) private var musicApp

  var body: some View {
    GeometryReader { proxy in
      let side = max(160, min(proxy.size.height * 0.5, proxy.size.width * 0.6))
      ZStack {
        background
        VStack(spacing: 28) {
          coverView.frame(width: side, height: side)
          if let media {
            VStack(spacing: 6) {
              Text(verbatim: media.title).font(.system(size: 34, weight: .bold)).lineLimit(2)
              Text(verbatim: media.artist).font(.system(size: 20)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
              if !media.album.isEmpty {
                Text(verbatim: media.album).font(.system(size: 15)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
              }
            }
            .multilineTextAlignment(.center)
            progress(media).frame(width: min(side * 1.4, 640))
            controls(media)
          } else {
            idle
          }
        }
        .padding(40)
      }
      .overlay(alignment: .topTrailing) { closeButton.padding(24) }
    }
    .foregroundStyle(.white)
    .environment(\.colorScheme, .dark)
  }

  private var background: some View {
    let tint = cover.flatMap(ArtworkTint.color(of:)) ?? Color(red: 0.14, green: 0.3, blue: 0.78)
    return LinearGradient(colors: [tint, tint.opacity(0.4), .black], startPoint: .top, endPoint: .bottom)
      .background(.black)
      .ignoresSafeArea()
  }

  @ViewBuilder private var coverView: some View {
    let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
    if let cover {
      Image(nsImage: cover).resizable().scaledToFill().clipShape(shape).shadow(radius: 30, y: 12)
    } else {
      shape.fill(.white.opacity(0.15))
        .overlay(Image(systemName: "music.note").font(.system(size: 64)).foregroundStyle(.white.opacity(0.7)))
    }
  }

  @ViewBuilder private func progress(_ media: NowPlaying) -> some View {
    if let duration = media.duration, duration > 0, media.position != nil {
      VStack(spacing: 6) {
        if let interval = media.progressInterval {
          LiveProgressBar(interval: interval, trackOpacity: 0.22).frame(height: 6)
        } else {
          let fraction = (NowPlayingClock.elapsed(media, at: .now) ?? 0) / duration
          Capsule().fill(.white.opacity(0.22))
            .overlay(alignment: .leading) {
              GeometryReader { proxy in Capsule().fill(.white).frame(width: proxy.size.width * fraction) }
            }
            .frame(height: 6)
        }
        // The times change once a second, and only while it plays.
        TimelineView(.periodic(from: .now, by: media.isPlaying ? 1 : 3600)) { context in
          let elapsed = NowPlayingClock.elapsed(media, at: context.date) ?? 0
          HStack {
            Text(verbatim: NowPlayingClock.text(elapsed))
            Spacer(minLength: 0)
            Text(verbatim: "-" + NowPlayingClock.text(max(0, duration - elapsed)))
          }
          .font(.system(size: 12, weight: .medium).monospacedDigit())
          .foregroundStyle(.white.opacity(0.7))
        }
      }
    }
  }

  private func controls(_ media: NowPlaying) -> some View {
    HStack(spacing: 40) {
      button("backward.fill", size: 26, label: "Previous") { send(.previous) }
      button(media.isPlaying ? "pause.fill" : "play.fill", size: 34, label: media.isPlaying ? "Pause" : "Play") {
        send(.togglePlayPause)
      }
      .frame(width: 72, height: 72)
      .background(.white.opacity(0.18), in: Circle())
      button("forward.fill", size: 26, label: "Next") { send(.next) }
    }
    .disabled(!canSendCommands)
  }

  private var idle: some View {
    let bundleID = musicApp.bundleID(lastPlayed: nil, isInstalled: AppOpener.isInstalled)
    let name = AppOpener.app(bundleID: bundleID)?.name ?? "Music"
    return VStack(spacing: 12) {
      Text("Nothing Playing").font(.system(size: 28, weight: .bold))
      Text("Play something in \(name).").font(.system(size: 16)).foregroundStyle(.white.opacity(0.7))
      Button {
        AppOpener.open(bundleID: bundleID)
      } label: {
        Text("Open \(name)")
          .font(.system(size: 14, weight: .semibold))
          .padding(.horizontal, 20)
          .frame(height: 34)
          .background(.white.opacity(0.18), in: Capsule())
      }
      .buttonStyle(.plain)
    }
  }

  private var closeButton: some View {
    Button(action: onClose) {
      Image(systemName: "xmark")
        .font(.system(size: 14, weight: .bold))
        .frame(width: 36, height: 36)
        .background(.white.opacity(0.2), in: Circle())
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text("Close"))
    .help(Text("Close (Esc)"))
  }

  private func button(_ symbol: String, size: CGFloat, label: LocalizedStringKey, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: size, weight: .semibold)).frame(width: 56, height: 56)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(label))
  }
}

/// A borderless window that can take keys: Space, Esc and the arrows.
final class NowPlayingFullScreenWindow: NSWindow {
  var onKey: ((NowPlayingFullScreenKey) -> Void)?

  override var canBecomeKey: Bool { true }

  override func keyDown(with event: NSEvent) {
    if let action = NowPlayingFullScreenKey.action(keyCode: event.keyCode) {
      onKey?(action)
    } else {
      super.keyDown(with: event)
    }
  }

  override func cancelOperation(_ sender: Any?) { onKey?(.close) }
}

/// Opens and closes the full-screen player over the screen the pointer is on. The window
/// exists only while it is open; closing it stops the reader's subscription with it.
@MainActor
public final class NowPlayingFullScreen {
  public static let shared = NowPlayingFullScreen()
  /// Posted as the player opens: the panel it was opened from closes, or it would stay
  /// open behind and take the first Esc.
  public static let didOpen = Notification.Name("dev.local.tsukumo.nowPlayingFullScreen.didOpen")
  private var window: NowPlayingFullScreenWindow?
  private var previousApp: NSRunningApplication?

  public var isOpen: Bool { window != nil }

  public func toggle(musicApp: MusicApp = .automatic) {
    if isOpen {
      close()
    } else {
      open(musicApp: musicApp)
    }
  }

  public func open(musicApp: MusicApp = .automatic) {
    guard window == nil else { return }
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
    guard let screen else { return }
    previousApp = NSWorkspace.shared.frontmostApplication
    let window = NowPlayingFullScreenWindow(
      contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.level = .popUpMenu
    window.backgroundColor = .black
    window.isOpaque = true
    window.hasShadow = false
    window.isReleasedWhenClosed = false
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    window.onKey = { [weak self] key in
      switch key {
      case .close: self?.close()
      case .command(let command): MediaCenter.shared.send(command)
      }
    }
    window.contentView = NSHostingView(
      rootView: NowPlayingFullScreenPlayer { [weak self] in self?.close() }
        .environment(\.preferredMusicApp, musicApp))
    window.setFrame(screen.frame, display: true)
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
    self.window = window
    NotificationCenter.default.post(name: Self.didOpen, object: nil)
  }

  public func close() {
    guard let window else { return }
    window.orderOut(nil)
    window.contentView = nil
    self.window = nil
    previousApp?.activate()
    previousApp = nil
  }
}
