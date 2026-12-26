// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import SwiftUI

/// Short activity on both sides of the notch.
struct IslandCompactView: View {
  let activity: IslandActivity
  let notchWidth: CGFloat
  let artwork: NSImage?
  let indicator: IslandPlaybackIndicator
  /// Paused music staying a while: its bars stand still.
  var isPlaying = true
  /// The user's picture for `.picture` (IslandPicture.swift).
  var picture: String?
  var downloadStyle = IslandDownloadStyle.ring

  var body: some View {
    HStack(spacing: 0) {
      leading.frame(width: IslandGeometry.earWidth)
      Color.clear.frame(width: notchWidth)
      trailing.frame(width: IslandGeometry.earWidth)
    }
    .font(.system(size: 12, weight: .semibold))
    .foregroundStyle(.white)
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private var leading: some View {
    switch activity {
    case .charging:
      Image(systemName: "bolt.fill").foregroundStyle(.green)
        .accessibilityLabel(Text("Power connected"))
    case .track:
      if let artwork {
        Image(nsImage: artwork).resizable().scaledToFill()
          .frame(width: 20, height: 20)
          .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
      } else {
        Image(systemName: "music.note")
      }
    case .event:
      Image(systemName: "calendar").foregroundStyle(.red)
    case .shelf:
      Image(systemName: "tray.full.fill").foregroundStyle(.white.opacity(0.85))
    case .download(let download):
      IslandDownloadLeading(download: download, style: downloadStyle)
    case .alert(let alert):
      Image(systemName: alert.symbol).foregroundStyle(alert.tint.color)
    case .hud(let kind, let level, let muted):
      Image(systemName: HUDMath.symbol(for: kind, level: level, muted: muted))
        .contentTransition(.symbolEffect(.replace))
        .accessibilityLabel(Text(kind == .volume ? "Volume" : "Brightness"))
    case .lock:
      EmptyView()
    }
  }

  @ViewBuilder private var trailing: some View {
    switch activity {
    case .charging(let percent):
      if let percent {
        Text(verbatim: "\(percent)%").monospacedDigit().foregroundStyle(.green)
      } else {
        Image(systemName: "powerplug.fill").foregroundStyle(.green)
      }
    case .track(let title):
      // Animated on purpose while the music plays (exception to DESIGN.md §5.1), but
      // by Core Animation: SwiftUI does not redraw the island on every frame.
      Group {
        switch indicator {
        case .waveform: IslandBars(style: .waveform, isPlaying: isPlaying)
        case .bars:
          IslandBars(style: .equalizer(colors: IslandArtworkPalette.colors(for: artwork)), isPlaying: isPlaying)
        case .still: Image(systemName: "waveform")
        case .picture: IslandPicture(path: picture, isPlaying: isPlaying)
        }
      }
      .accessibilityElement()
      .accessibilityLabel(Text(verbatim: title))
    case .shelf(let count):
      Text(verbatim: "\(count)").monospacedDigit()
        .accessibilityLabel(Text(count == 1 ? "1 file on the Shelf" : "\(count) files on the Shelf"))
    case .download(let download):
      IslandDownloadTrailing(download: download, style: downloadStyle)
    case .event(let title, let minutes):
      Text(verbatim: "\(minutes) min").monospacedDigit()
        .accessibilityLabel(Text(verbatim: "\(title), \(minutes) min"))
    case .alert(let alert):
      Text(verbatim: alert.short).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(alert.tint.color)
        .accessibilityLabel(Text(verbatim: alert.title))
    case .hud(_, let level, let muted):
      IslandHUDMiniBar(level: level, muted: muted)
    case .lock:
      EmptyView()
    }
  }
}
