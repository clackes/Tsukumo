// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// A picture's frames, decoded once at the ear's size, and how long each one shows.
struct PictureFrames {
  /// More frames than this are cut: a long GIF would hold many images in memory.
  static let frameLimit = 120
  /// Delays under this read as 0.1 s, as browsers play such GIFs.
  static let shortestDelay = 0.02

  let images: [CGImage]
  let durations: [Double]

  var total: Double { durations.reduce(0, +) }

  /// When each frame starts, as a share of the whole, and 1 at the end: the key times
  /// of a discrete keyframe animation.
  var keyTimes: [Double] {
    let total = max(total, .leastNonzeroMagnitude)
    var start = 0.0
    var times: [Double] = []
    for duration in durations {
      times.append(start / total)
      start += duration
    }
    return times + [1]
  }

  /// The frames of a GIF, an animated PNG or a still picture, at most `pixels` on
  /// their longer side; nil when the file is not a picture.
  init?(url: URL, pixels: Int) {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let count = min(CGImageSourceGetCount(source), Self.frameLimit)
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
      kCGImageSourceCreateThumbnailWithTransform: true,
    ]
    var images: [CGImage] = []
    var durations: [Double] = []
    for index in 0..<count {
      guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { continue }
      images.append(image)
      durations.append(Self.delay(source: source, index: index))
    }
    guard !images.isEmpty else { return nil }
    self.images = images
    self.durations = durations
  }

  private static func delay(source: CGImageSource, index: Int) -> Double {
    let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
    let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any]
    let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any]
    let value =
      gif?[kCGImagePropertyGIFUnclampedDelayTime] ?? gif?[kCGImagePropertyGIFDelayTime]
      ?? png?[kCGImagePropertyAPNGUnclampedDelayTime] ?? png?[kCGImagePropertyAPNGDelayTime]
    let delay = (value as? NSNumber)?.doubleValue ?? 0.1
    return delay < shortestDelay ? 0.1 : delay
  }
}

/// NotchNook's GIF beside the notch while music plays. Core Animation plays the frames
/// (a discrete keyframe animation of the layer's contents), so the app does nothing per
/// frame; it stands on the first frame while the music is paused or with Reduce Motion.
/// Without a picture it shows the waveform.
struct IslandPicture: View {
  let path: String?
  let isPlaying: Bool

  var body: some View {
    if let path {
      IslandPictureLayer(path: path, isPlaying: isPlaying).frame(width: 20, height: 20)
    } else {
      IslandBars(style: .waveform, isPlaying: isPlaying)
    }
  }
}

private struct IslandPictureLayer: NSViewRepresentable {
  let path: String
  let isPlaying: Bool

  func makeNSView(context: Context) -> IslandPictureView { IslandPictureView() }

  func updateNSView(_ view: IslandPictureView, context: Context) {
    view.configure(path: path, isPlaying: isPlaying)
  }
}

@MainActor
final class IslandPictureView: NSView {
  private static let animationKey = "frames"
  private var path: String?
  private var frames: PictureFrames?
  private var isPlaying = false

  init() {
    super.init(frame: .zero)
    layer = CALayer()
    wantsLayer = true
    layer?.contentsGravity = .resizeAspect
    layer?.actions = ["contents": NSNull()]
    setAccessibilityElement(false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) unused") }

  func configure(path: String, isPlaying: Bool) {
    if path != self.path {
      self.path = path
      frames = PictureFrames(url: URL(fileURLWithPath: path), pixels: 48)
      layer?.contents = frames?.images.first
      self.isPlaying = !isPlaying
    }
    guard isPlaying != self.isPlaying else { return }
    self.isPlaying = isPlaying
    layer?.removeAnimation(forKey: Self.animationKey)
    guard isPlaying, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let frames, frames.images.count > 1
    else { return }
    let animation = CAKeyframeAnimation(keyPath: "contents")
    animation.values = frames.images
    animation.keyTimes = frames.keyTimes.map { NSNumber(value: $0) }
    animation.calculationMode = .discrete
    animation.duration = frames.total
    animation.repeatCount = .infinity
    animation.isRemovedOnCompletion = false
    layer?.add(animation, forKey: Self.animationKey)
  }
}

/// The copy of the chosen picture in Tsukumo's folder, so it is read later without
/// asking for the folder it came from.
enum IslandPictureStore {
  static let largestFile = 8 * 1024 * 1024
  static var folder: URL {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return support.appendingPathComponent("Tsukumo/Island", isDirectory: true)
  }

  /// Copies `source` as the picture, in place of the previous copy; throws when it is
  /// not a picture or is larger than 8 MB.
  static func store(_ source: URL, in folder: URL = folder) throws -> URL {
    let size = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    guard size > 0, size <= largestFile, PictureFrames(url: source, pixels: 16) != nil else {
      throw CocoaError(.fileReadCorruptFile)
    }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    removeAll(in: folder)
    let ext = source.pathExtension.isEmpty ? "gif" : source.pathExtension.lowercased()
    let target = folder.appendingPathComponent("picture-\(UUID().uuidString.prefix(8)).\(ext)")
    try FileManager.default.copyItem(at: source, to: target)
    return target
  }

  /// Deletes the copies, only those in the folder.
  static func removeAll(in folder: URL = folder) {
    let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    for file in files where file.lastPathComponent.hasPrefix("picture-") {
      try? FileManager.default.removeItem(at: file)
    }
  }
}

/// Settings → Island: the picture shown with "While playing: Picture".
struct IslandPictureRow: View {
  let module: IslandModule
  let hasPicture: Bool

  var body: some View {
    LabeledContent {
      Button(hasPicture ? "Change Picture…" : "Choose Picture…") { module.choosePlaybackPicture() }
    } label: {
      Text("Picture")
      Text("A GIF plays beside the notch while the music plays and stands still while it is paused.")
    }
  }
}

extension IslandModule {
  /// "Choose Picture…": a GIF or another picture, copied into Tsukumo's folder.
  func choosePlaybackPicture() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.allowedContentTypes = [.gif, .png, .image]
    panel.prompt = String(localized: "Use Picture")
    NSApp.activate()
    guard panel.runModal() == .OK, let url = panel.url, let copy = try? IslandPictureStore.store(url) else { return }
    setPlaybackPicture(copy.path)
    setPlaybackIndicator(.picture)
  }

  func setPlaybackPicture(_ path: String?) {
    guard let model, model.playbackPicture != path else { return }
    model.playbackPicture = path
    try? context.settings.set(path, forKey: "playbackPicture", moduleID: Self.descriptor.id)
  }
}
