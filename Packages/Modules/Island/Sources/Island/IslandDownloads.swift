// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import SwiftUI

/// What the closed notch shows of the downloads under way: how many, and how much of
/// them all is done.
struct DownloadSummary: Equatable, Sendable {
  var percent: Int
  var count: Int
  /// The kind of the file first seen among them, for its icon.
  var fileExtension = ""
  /// Until the last of them ends, rounded for the label; nil when unknown or not asked for.
  var secondsLeft: Int?
}

/// NotchNook's downloads live activity: the browsers' downloads into the Downloads
/// folder, as macOS publishes them for Finder's progress bars (`Progress`'s file
/// subscription). Nothing in the folder is read and nothing asks for access: the
/// system tells the watcher about each download, its progress and its end. While one
/// runs, its progress is read twice a second; with none, nothing runs.
@MainActor
final class DownloadWatch {
  struct Item: Equatable {
    var name: String
    var fraction: Double
    /// Where the file will be once done; nil when the system did not say.
    var url: URL?
    /// When it was first seen and how much was done then: its pace (IslandDownloadStyle.swift).
    var began = SuspendingClock.now
    var startFraction = 0.0

    func secondsLeft(at now: SuspendingClock.Instant) -> Int? {
      DownloadTime.left(fraction: fraction, from: startFraction, elapsed: began.duration(to: now) / .seconds(1))
    }
  }

  static let pace: Duration = .milliseconds(500)
  /// Partial files' extensions (Safari, Chrome and Edge, Firefox), left out of names.
  nonisolated static let partialExtensions: Set<String> = ["download", "crdownload", "part", "partial"]

  var onChange: ((DownloadSummary?) -> Void)?
  /// A download finished whole: its name, without the partial file's extension, and
  /// where the finished file is.
  var onFinish: ((String, URL?) -> Void)?
  /// The time left is worked out only for the style that shows it.
  var tellsTime = false {
    didSet { if tellsTime != oldValue { report() } }
  }
  private(set) var items: [ObjectIdentifier: Item] = [:]
  private var progresses: [ObjectIdentifier: Progress] = [:]
  private var subscriber: Any?
  private var ticking: Task<Void, Never>?
  private var reported: DownloadSummary?

  func start(folder: URL) {
    guard subscriber == nil else { return }
    subscriber = Progress.addSubscriber(forFileURL: folder, withPublishingHandler: Self.handler(for: self))
  }

  func stop() {
    if let subscriber { Progress.removeSubscriber(subscriber) }
    subscriber = nil
    ticking?.cancel()
    ticking = nil
    items = [:]
    progresses = [:]
    report()
  }

  /// The system calls this off the main thread: it only hands the progress over.
  private nonisolated static func handler(for watch: DownloadWatch) -> Progress.PublishingHandler {
    { @Sendable [weak watch] progress in
      guard isDownload(kind: progress.kind, operation: progress.fileOperationKind) else { return nil }
      nonisolated(unsafe) let progress = progress
      let id = ObjectIdentifier(progress)
      let url = progress.userInfo[.fileURLKey] as? URL
      Task { @MainActor in watch?.began(progress, id: id, url: url) }
      return { @Sendable in Task { @MainActor in watch?.ended(id: id) } }
    }
  }

  /// A file's download, or an AirDrop arriving; not a copy or an unzip.
  nonisolated static func isDownload(kind: ProgressKind?, operation: Progress.FileOperationKind?) -> Bool {
    guard kind == .file else { return false }
    guard let operation else { return true }
    return operation == .downloading || operation == .receiving
  }

  /// The file's name as it will be once done.
  nonisolated static func name(of url: URL?) -> String {
    finished(url)?.lastPathComponent ?? ""
  }

  /// The file once done: the partial file's extension left out.
  nonisolated static func finished(_ url: URL?) -> URL? {
    guard let url else { return nil }
    return partialExtensions.contains(url.pathExtension.lowercased()) ? url.deletingPathExtension() : url
  }

  /// All the downloads at once: the share done of their sum, each counting the same.
  /// The time left is the longest one, and unknown while any of them is.
  nonisolated static func summary(
    of items: [Item], tellsTime: Bool = false, at now: SuspendingClock.Instant = .now
  ) -> DownloadSummary? {
    guard let first = items.min(by: { $0.began < $1.began }) else { return nil }
    let done = items.map { min(max($0.fraction, 0), 1) }.reduce(0, +) / Double(items.count)
    let times = tellsTime ? items.filter { $0.fraction < 1 }.map { $0.secondsLeft(at: now) } : []
    return DownloadSummary(
      percent: Int((done * 100).rounded(.down)), count: items.count,
      fileExtension: (first.name as NSString).pathExtension,
      secondsLeft: times.contains(nil) ? nil : times.compactMap(\.self).max())
  }

  private func began(_ progress: Progress, id: ObjectIdentifier, url: URL?) {
    guard subscriber != nil else { return }
    progresses[id] = progress
    let fraction = progress.fractionCompleted
    items[id] = Item(name: Self.name(of: url), fraction: fraction, url: Self.finished(url), startFraction: fraction)
    report()
    tick()
  }

  private func ended(id: ObjectIdentifier) {
    guard let progress = progresses.removeValue(forKey: id), var item = items.removeValue(forKey: id) else { return }
    item.fraction = progress.fractionCompleted
    if progress.isFinished || item.fraction >= 0.999, !progress.isCancelled { onFinish?(item.name, item.url) }
    report()
  }

  private func tick() {
    guard ticking == nil else { return }
    ticking = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: Self.pace, tolerance: .milliseconds(100))
        guard let self, !Task.isCancelled, !self.progresses.isEmpty else { break }
        for (id, progress) in self.progresses { self.items[id]?.fraction = progress.fractionCompleted }
        self.report()
      }
      self?.ticking = nil
    }
  }

  /// Only a change of the whole percent, or of the time shown, reaches the island.
  private func report() {
    let summary = Self.summary(of: Array(items.values), tellsTime: tellsTime)
    guard summary != reported else { return }
    reported = summary
    onChange?(summary)
  }
}

extension IslandModule {
  func setDownloadActivityEnabled(_ value: Bool) {
    guard let model, model.downloadActivityEnabled != value else { return }
    model.downloadActivityEnabled = value
    try? context.settings.set(value, forKey: "downloadActivityEnabled", moduleID: Self.descriptor.id)
    if value { startDownloads() } else { stopDownloads() }
    update()
  }

  func startDownloads() {
    guard downloads == nil,
      let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    else { return }
    let watch = DownloadWatch()
    watch.tellsTime = model?.downloadStyle.tellsTime ?? false
    watch.onChange = { [weak self] summary in
      self?.model?.download = summary
      self?.update()
    }
    watch.onFinish = { [weak self] name, url in self?.downloadFinished(name: name, url: url) }
    watch.start(folder: folder)
    downloads = watch
    context.resources.add(.observer) { [weak watch] in watch?.stop() }
  }

  func stopDownloads() {
    downloads?.stop()
    downloads = nil
    model?.download = nil
  }

  /// NotchNook's card when a download ends, for 4 s: its name and "Show in Finder"
  /// (without a file to show, "Done" beside the notch for 3 s).
  func downloadFinished(name: String, url: URL?) {
    let alert = Self.downloadedAlert(name, canReveal: url != nil)
    finishedDownload = url.map { (alert.id, $0) }
    show(.alert(alert), for: url == nil ? .seconds(3) : .seconds(4))
  }

  /// The card's button: the file in Finder. True when the alert was a download's.
  func revealDownload(alertID: UUID) -> Bool {
    guard let finishedDownload, finishedDownload.alertID == alertID else { return false }
    self.finishedDownload = nil
    NSWorkspace.shared.activateFileViewerSelecting([finishedDownload.url])
    return true
  }

  static let revealAction = "reveal"

  static func downloadedAlert(_ name: String, canReveal: Bool = false) -> NotchAlert {
    NotchAlert(
      symbol: "arrow.down.circle.fill", short: String(localized: "Done"),
      title: name.isEmpty ? String(localized: "Download finished") : name, tint: .green,
      actions: canReveal
        ? [
          NotchAlert.Action(
            id: revealAction, title: String(localized: "Show in Finder"), symbol: "folder", isPrimary: true)
        ]
        : [])
  }
}

/// The arrow in a ring that fills as the downloads go on, left of the notch.
struct IslandDownloadRing: View {
  let percent: Int

  var body: some View {
    ZStack {
      Circle().stroke(.white.opacity(0.25), lineWidth: 2)
      Circle().trim(from: 0, to: CGFloat(percent) / 100)
        .stroke(.cyan, style: StrokeStyle(lineWidth: 2, lineCap: .round))
        .rotationEffect(.degrees(-90))
      Image(systemName: "arrow.down").font(.system(size: 8, weight: .bold))
    }
    .frame(width: 16, height: 16)
    .accessibilityHidden(true)
  }
}

/// Settings → Island → Shelf.
struct IslandDownloadsToggle: View {
  let module: IslandModule
  let isOn: Bool

  var body: some View {
    Toggle(
      "Show downloads beside the notch",
      isOn: Binding(get: { isOn }, set: { module.setDownloadActivityEnabled($0) }))
  }
}
