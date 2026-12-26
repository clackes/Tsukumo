// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MediaKit
import ModuleKit
import SwiftUI
import Testing

@testable import Island

/// NotchNook's downloads live activity: the browsers' downloads beside the closed notch.
@Suite("Downloads beside the notch")
@MainActor
struct IslandDownloadsTests {
  @Test("names lose the partial file's extension; copies and unzips are not downloads")
  func names() {
    #expect(DownloadWatch.name(of: URL(fileURLWithPath: "/d/Movie.mp4.download")) == "Movie.mp4")
    #expect(DownloadWatch.name(of: URL(fileURLWithPath: "/d/Setup.dmg.crdownload")) == "Setup.dmg")
    #expect(DownloadWatch.name(of: URL(fileURLWithPath: "/d/a.zip.part")) == "a.zip")
    #expect(DownloadWatch.name(of: URL(fileURLWithPath: "/d/Notes.pdf")) == "Notes.pdf")
    #expect(DownloadWatch.name(of: nil).isEmpty)
    #expect(DownloadWatch.finished(URL(fileURLWithPath: "/d/a.zip.part")) == URL(fileURLWithPath: "/d/a.zip"))
    #expect(DownloadWatch.isDownload(kind: .file, operation: .downloading))
    #expect(DownloadWatch.isDownload(kind: .file, operation: .receiving))
    #expect(DownloadWatch.isDownload(kind: .file, operation: nil))
    #expect(!DownloadWatch.isDownload(kind: .file, operation: .copying))
    #expect(!DownloadWatch.isDownload(kind: .file, operation: .decompressingAfterDownloading))
    #expect(!DownloadWatch.isDownload(kind: nil, operation: .downloading))
  }

  @Test("several downloads count the same toward the percent")
  func summary() {
    #expect(DownloadWatch.summary(of: []) == nil)
    let items = [DownloadWatch.Item(name: "a", fraction: 0.5), DownloadWatch.Item(name: "b", fraction: 0.25)]
    #expect(DownloadWatch.summary(of: items) == DownloadSummary(percent: 37, count: 2))
    #expect(DownloadWatch.summary(of: [DownloadWatch.Item(name: "a", fraction: 1.4)])?.percent == 100)
  }

  @Test("off by default; on, a download rests after the lock and before the music")
  func resting() {
    let model = IslandModel()
    model.download = DownloadSummary(percent: 40, count: 1)
    #expect(!model.downloadActivityEnabled)
    #expect(IslandModule.restingActivity(of: model, screenLocked: false) == nil)
    model.downloadActivityEnabled = true
    #expect(
      IslandModule.restingActivity(of: model, screenLocked: false) == .download(DownloadSummary(percent: 40, count: 1)))
    #expect(IslandModule.restingActivity(of: model, screenLocked: true) == .lock(isLocked: true))
    model.media = NowPlaying(
      title: "Song", artist: "Artist", album: "", isPlaying: true, duration: 100, position: 1, updatedAt: Date(),
      bundleID: "com.apple.Music")
    #expect(
      IslandModule.restingActivity(of: model, screenLocked: false) == .download(DownloadSummary(percent: 40, count: 1)))
    model.download = nil
    #expect(IslandModule.restingActivity(of: model, screenLocked: false) == .track(title: "Song"))
    #expect(
      IslandGeometry.presentation(
        isOpen: false, activity: .download(DownloadSummary(percent: 1, count: 1)), hasNotch: true) == .compact)
  }

  @Test("a published download is followed to its end, with no folder read")
  func follows() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tsk-downloads-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let watch = DownloadWatch()
    var summaries: [DownloadSummary?] = []
    var finished: [String] = []
    var files: [URL?] = []
    watch.onChange = { summaries.append($0) }
    watch.onFinish = { name, url in
      finished.append(name)
      files.append(url)
    }
    watch.start(folder: folder)
    defer { watch.stop() }
    let progress = Progress(totalUnitCount: 100)
    progress.kind = .file
    progress.fileOperationKind = .downloading
    progress.setUserInfoObject(folder.appendingPathComponent("Movie.mp4.download"), forKey: .fileURLKey)
    progress.publish()
    try await waitUntil { watch.items.count == 1 }
    progress.completedUnitCount = 60
    try await waitUntil { summaries.last == DownloadSummary(percent: 60, count: 1, fileExtension: "mp4") }
    progress.completedUnitCount = 100
    progress.unpublish()
    try await waitUntil { finished == ["Movie.mp4"] }
    #expect(files == [folder.appendingPathComponent("Movie.mp4")])
    #expect(watch.items.isEmpty)
    #expect(summaries.last == .some(nil))
  }

  @Test("a cancelled download is not announced")
  func cancelled() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tsk-downloads-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let watch = DownloadWatch()
    var finished: [String] = []
    watch.onFinish = { name, _ in finished.append(name) }
    watch.start(folder: folder)
    defer { watch.stop() }
    let progress = Progress(totalUnitCount: 100)
    progress.kind = .file
    progress.fileOperationKind = .downloading
    progress.setUserInfoObject(folder.appendingPathComponent("a.zip.crdownload"), forKey: .fileURLKey)
    progress.publish()
    try await waitUntil { watch.items.count == 1 }
    progress.completedUnitCount = 30
    progress.cancel()
    progress.unpublish()
    try await waitUntil { watch.items.isEmpty }
    #expect(finished.isEmpty)
  }

  @Test("the ring and the percent render beside the notch")
  func renders() throws {
    let view = IslandCompactView(
      activity: .download(DownloadSummary(percent: 42, count: 1)), notchWidth: 180, artwork: nil, indicator: .waveform
    )
    .frame(height: 32)
    .background(Color.black)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    #expect(try #require(renderer.cgImage).width > 0)
    #expect(IslandModule.downloadedAlert("Movie.mp4").title == "Movie.mp4")
    #expect(IslandModule.downloadedAlert("").actions.isEmpty)
    let card = IslandModule.downloadedAlert("Movie.mp4", canReveal: true)
    #expect(card.actions.map(\.id) == [IslandModule.revealAction])
    #expect(IslandActivity.alert(card).hasActions)
  }

  private func waitUntil(_ condition: () -> Bool) async throws {
    for _ in 0..<60 where !condition() {
      try await Task.sleep(for: .milliseconds(50))
    }
    #expect(condition())
  }
}
