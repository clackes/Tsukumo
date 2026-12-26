// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import SwiftUI
import UniformTypeIdentifiers

/// NotchNook's three looks for the downloads beside the closed notch: a ring with the
/// percent, the file's icon with the time left, or a bar.
enum IslandDownloadStyle: String, Codable, CaseIterable, Sendable {
  case ring, fileIcon, bar

  var title: LocalizedStringKey {
    switch self {
    case .ring: "Ring and percentage"
    case .fileIcon: "File icon and time left"
    case .bar: "Bar"
    }
  }

  /// Only the file icon says how long is left: the others need no estimate, and no
  /// redraw when it changes.
  var tellsTime: Bool { self == .fileIcon }
}

/// How long a download still takes, from its own pace since it was first seen.
enum DownloadTime {
  /// Too early to tell before this many seconds.
  static let warmUp = 2.0

  /// Seconds left, or nil while the pace is unknown or beyond a day.
  static func left(fraction: Double, from start: Double, elapsed: Double) -> Int? {
    let done = fraction - start
    guard elapsed >= warmUp, done > 0, fraction < 1 else { return nil }
    let seconds = elapsed * (1 - fraction) / done
    guard seconds < 86_400 else { return nil }
    return rounded(seconds)
  }

  /// Rounded up as the label shows it (5 s steps, then minutes, then hours), so that
  /// the island redraws only when the label changes.
  static func rounded(_ seconds: Double) -> Int {
    let step: Double = seconds <= 55 ? 5 : seconds <= 59 * 60 ? 60 : 3600
    return max(Int((seconds / step).rounded(.up) * step), 5)
  }

  static func label(_ seconds: Int) -> String {
    switch seconds {
    case ..<60: "\(seconds) s"
    case ..<3600: "\(seconds / 60) min"
    default: "\(seconds / 3600) h"
    }
  }
}

/// The icon of a kind of file, from its extension alone: the file is never touched.
@MainActor
enum DownloadIconCache {
  private static var icons: [String: NSImage] = [:]

  static func icon(for fileExtension: String) -> NSImage {
    let key = fileExtension.lowercased()
    if let cached = icons[key] { return cached }
    let icon = NSWorkspace.shared.icon(for: UTType(filenameExtension: key) ?? .data)
    icons[key] = icon
    return icon
  }
}

/// Left of the notch: the ring, the file's icon, or the arrow of the bar.
struct IslandDownloadLeading: View {
  let download: DownloadSummary
  let style: IslandDownloadStyle

  var body: some View {
    switch style {
    case .ring:
      IslandDownloadRing(percent: download.percent)
    case .fileIcon:
      Image(nsImage: DownloadIconCache.icon(for: download.fileExtension))
        .resizable().scaledToFit()
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    case .bar:
      Image(systemName: "arrow.down.circle.fill").foregroundStyle(.cyan)
        .accessibilityHidden(true)
    }
  }
}

/// Right of the notch: the percent, the time left (the percent until it is known), or the bar.
struct IslandDownloadTrailing: View {
  let download: DownloadSummary
  let style: IslandDownloadStyle

  static let barWidth: CGFloat = 36

  var body: some View {
    content
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(
        Text(
          download.count == 1
            ? "Downloading, \(download.percent)%" : "\(download.count) downloads, \(download.percent)%")
      )
      .accessibilityValue(Text(verbatim: timeLeft ?? ""))
  }

  private var timeLeft: String? {
    style.tellsTime ? download.secondsLeft.map(DownloadTime.label) : nil
  }

  @ViewBuilder private var content: some View {
    if style == .bar {
      ZStack(alignment: .leading) {
        Capsule().fill(.white.opacity(0.22))
        Capsule().fill(.cyan).frame(width: Self.barWidth * CGFloat(min(max(download.percent, 0), 100)) / 100)
      }
      .frame(width: Self.barWidth, height: 5)
    } else {
      Text(verbatim: timeLeft ?? "\(download.percent)%")
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.cyan)
    }
  }
}

extension IslandModule {
  func setDownloadStyle(_ style: IslandDownloadStyle) {
    guard let model, model.downloadStyle != style else { return }
    model.downloadStyle = style
    try? context.settings.set(style, forKey: "downloadStyle", moduleID: Self.descriptor.id)
    downloads?.tellsTime = style.tellsTime
  }
}

/// Settings → Island → Shelf, under "Show downloads beside the notch".
struct IslandDownloadStyleRow: View {
  let model: IslandModel?
  let module: IslandModule

  var body: some View {
    Picker(
      "Download style",
      selection: Binding(get: { model?.downloadStyle ?? .ring }, set: { module.setDownloadStyle($0) })
    ) {
      ForEach(IslandDownloadStyle.allCases, id: \.self) { style in
        Text(style.title).tag(style)
      }
    }
    .disabled(model?.downloadActivityEnabled != true)
  }
}
