// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import MediaKit
import SwiftUI

extension IslandModule {
  func setTrackChangePeeks(_ value: Bool) {
    guard let model, model.trackChangePeeks != value else { return }
    model.trackChangePeeks = value
    try? context.settings.set(value, forKey: "trackChangePeeks", moduleID: Self.descriptor.id)
    update()
  }
}

/// NotchNook's peek on song change: under the notch band, the cover, the title and the
/// artist of the track that just started, for as long as the track activity lasts.
struct IslandTrackPeekRow: View {
  let media: NowPlaying?
  let artwork: NSImage?
  let notchHeight: CGFloat

  static let coverSize: CGFloat = 32

  var body: some View {
    VStack(spacing: 0) {
      Color.clear.frame(height: notchHeight)
      HStack(spacing: 10) {
        cover
        // Long titles slide to show their end, as NotchNook's live activities.
        VStack(alignment: .leading, spacing: 1) {
          MarqueeText(media?.title ?? "", font: .system(size: 12.5, weight: .semibold))
          MarqueeText(media?.artist ?? "", font: .system(size: 11))
            .foregroundStyle(.white.opacity(0.55))
        }
        Spacer(minLength: 0)
      }
      .foregroundStyle(.white)
      .padding(.horizontal, 16)
      .frame(height: IslandGeometry.trackPeekRowHeight - 4, alignment: .center)
    }
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private var cover: some View {
    Group {
      if let artwork {
        Image(nsImage: artwork).resizable().scaledToFill()
      } else {
        ZStack {
          Color.white.opacity(0.12)
          Image(systemName: "music.note").font(.system(size: 13, weight: .semibold))
        }
      }
    }
    .frame(width: Self.coverSize, height: Self.coverSize)
    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    .accessibilityHidden(true)
  }
}
