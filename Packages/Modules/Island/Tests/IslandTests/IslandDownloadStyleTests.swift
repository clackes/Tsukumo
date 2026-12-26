// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import SwiftUI
import Testing

@testable import Island

/// NotchNook's file-icon and bar looks for the downloads, beside the ring.
@Suite("Download styles beside the notch")
@MainActor
struct IslandDownloadStyleTests {
  @Test("the ring stays the default; the saved names do not change")
  func styles() {
    #expect(IslandModel().downloadStyle == .ring)
    #expect(IslandDownloadStyle.allCases.map(\.rawValue) == ["ring", "fileIcon", "bar"])
    #expect(IslandDownloadStyle.allCases.filter(\.tellsTime) == [.fileIcon])
  }

  @Test("the time left follows the pace since the download was first seen")
  func pace() {
    // 20% in 10 s, 60% to go: 30 s.
    #expect(DownloadTime.left(fraction: 0.4, from: 0.2, elapsed: 10) == 30)
    #expect(DownloadTime.left(fraction: 0.4, from: 0.2, elapsed: 1) == nil)
    #expect(DownloadTime.left(fraction: 0.2, from: 0.2, elapsed: 10) == nil)
    #expect(DownloadTime.left(fraction: 1, from: 0.2, elapsed: 10) == nil)
    #expect(DownloadTime.left(fraction: 0.0001, from: 0, elapsed: 60) == nil)
  }

  @Test("the time left is rounded up to what the label shows")
  func labels() {
    let shown = [1.0, 31, 55, 56, 61, 3540, 3541, 7300].map { DownloadTime.label(DownloadTime.rounded($0)) }
    #expect(shown == ["5 s", "35 s", "55 s", "1 min", "2 min", "59 min", "1 h", "3 h"])
  }

  @Test("several downloads: the first one's kind of file, the longest time, none while one is unknown")
  func several() {
    let now = SuspendingClock.now
    let movie = DownloadWatch.Item(name: "Movie.mp4", fraction: 0.5, began: now - .seconds(20))
    let disk = DownloadWatch.Item(name: "Setup.dmg", fraction: 0.2, began: now - .seconds(10))
    let new = DownloadWatch.Item(name: "a.zip", fraction: 0, began: now)
    let both = DownloadWatch.summary(of: [disk, movie], tellsTime: true, at: now)
    #expect(both == DownloadSummary(percent: 35, count: 2, fileExtension: "mp4", secondsLeft: 40))
    #expect(DownloadWatch.summary(of: [disk, movie], at: now)?.secondsLeft == nil)
    #expect(DownloadWatch.summary(of: [disk, movie, new], tellsTime: true, at: now)?.secondsLeft == nil)
    let done = DownloadWatch.Item(name: "b.zip", fraction: 1, began: now)
    #expect(DownloadWatch.summary(of: [movie, done], tellsTime: true, at: now)?.secondsLeft == 20)
  }

  @Test("an icon comes from the extension alone, whatever its case; unknown ones get the plain document")
  func icons() {
    #expect(DownloadIconCache.icon(for: "PDF") === DownloadIconCache.icon(for: "pdf"))
    #expect(DownloadIconCache.icon(for: "").isValid)
    #expect(DownloadIconCache.icon(for: "tsk-unknown").isValid)
  }

  @Test("each style draws beside the notch within the same width, and differently")
  func renders() throws {
    let download = DownloadSummary(percent: 42, count: 1, fileExtension: "pdf", secondsLeft: 120)
    var images: [Data] = []
    for style in IslandDownloadStyle.allCases {
      let view = IslandCompactView(
        activity: .download(download), notchWidth: 180, artwork: nil, indicator: .waveform, downloadStyle: style
      )
      .frame(height: 32)
      .background(Color.black)
      let renderer = ImageRenderer(content: view)
      renderer.scale = 2
      let image = try #require(renderer.cgImage)
      #expect(image.width == Int(180 + IslandGeometry.earWidth * 2) * 2)
      let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
      if let folder = ProcessInfo.processInfo.environment["TMP_RENDER"] {
        try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(style.rawValue).png"))
      }
      images.append(png)
    }
    #expect(Set(images).count == 3)
  }
}
