// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import ImageIO
import Observation

/// Something that was copied.
struct ClipboardEntry: Identifiable, Equatable, Sendable {
  enum Content: Equatable, Sendable {
    case text(String)
    case link(URL)
    case files([URL])
    /// PNG or TIFF data as it was copied.
    case image(Data, type: String)
    case color(red: Double, green: Double, blue: Double, alpha: Double)
  }

  let id: UUID
  var content: Content
  var date: Date
  /// The bundle identifier of the app in front when it was copied, as NotchNook's app icons.
  var sourceApp: String?

  init(id: UUID = UUID(), content: Content, date: Date = Date(), sourceApp: String? = nil) {
    self.id = id
    self.content = content
    self.date = date
    self.sourceApp = sourceApp
  }

  /// The kinds the panel can filter by, as NotchNook's type filters.
  enum Kind: String, CaseIterable, Sendable {
    case text, link, image, file, color

    var symbol: String {
      switch self {
      case .text: "text.alignleft"
      case .link: "link"
      case .image: "photo"
      case .file: "doc"
      case .color: "paintpalette"
      }
    }
  }

  var kind: Kind {
    switch content {
    case .text: .text
    case .link: .link
    case .image: .image
    case .files: .file
    case .color: .color
    }
  }

  var isImage: Bool { kind == .image }

  /// Whether the copy holds `query`, ignoring case and accents; a file matches on its whole path.
  func matches(_ query: String) -> Bool {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return true }
    switch content {
    case .text(let text): return text.localizedStandardContains(query)
    case .files(let urls): return urls.contains { $0.path.localizedStandardContains(query) }
    case .link, .image, .color: return preview.localizedStandardContains(query)
    }
  }

  /// One line for the list.
  var preview: String {
    switch content {
    case .text(let text):
      text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
    case .link(let url): url.absoluteString
    case .files(let urls): urls.map(\.lastPathComponent).joined(separator: ", ")
    case .image: String(localized: "Image")
    case .color(let red, let green, let blue, _):
      String(format: "#%02X%02X%02X", Int(red * 255), Int(green * 255), Int(blue * 255))
    }
  }
}

/// Whether macOS lets Tsukumo read what other apps copy (Privacy & Security →
/// Paste from Other Apps). Until "Allow" is chosen there, every read shows an alert.
enum ClipboardAccess: Equatable, Sendable {
  case allowed
  /// Never asked, or "Ask": reading now would show an alert.
  case needsPermission
  case denied

  init(_ behavior: NSPasteboard.AccessBehavior) {
    switch behavior {
    case .alwaysAllow: self = .allowed
    case .alwaysDeny: self = .denied
    default: self = .needsPermission
    }
  }
}

/// The latest copies, newest first, in memory only: nothing is written to disk and
/// the history goes when Tsukumo quits.
@MainActor
@Observable
final class ClipboardHistory {
  private(set) var entries: [ClipboardEntry] = []
  var access = ClipboardAccess.allowed
  /// How many copies are kept, at least one; a smaller limit drops the oldest at once.
  var limit: Int {
    get { storedLimit }
    set {
      storedLimit = max(1, newValue)
      trim()
    }
  }
  private var storedLimit: Int
  /// How many bytes all copied images may take together; past it the oldest images go.
  let imageBudget: Int
  /// Small versions of copied images, made once.
  @ObservationIgnored private var thumbnails: [UUID: NSImage] = [:]

  /// 64 MB of images: eight of the largest kept, whatever the limit.
  static let defaultImageBudget = 64 * 1024 * 1024

  init(limit: Int = 30, imageBudget: Int = ClipboardHistory.defaultImageBudget) {
    storedLimit = max(1, limit)
    self.imageBudget = max(0, imageBudget)
  }

  /// A copy of something already in the list brings it back to the top, with the app
  /// it now came from; a copy made again from Tsukumo (`sourceApp` nil) keeps the old one.
  func add(_ content: ClipboardEntry.Content, from sourceApp: String? = nil, date: Date = Date()) {
    if let index = entries.firstIndex(where: { $0.content == content }) {
      var entry = entries.remove(at: index)
      entry.date = date
      if let sourceApp { entry.sourceApp = sourceApp }
      entries.insert(entry, at: 0)
      return
    }
    entries.insert(ClipboardEntry(content: content, date: date, sourceApp: sourceApp), at: 0)
    trim()
  }

  /// The kinds in the history, in the filters' order.
  var kinds: [ClipboardEntry.Kind] {
    let present = Set(entries.map(\.kind))
    return ClipboardEntry.Kind.allCases.filter(present.contains)
  }

  /// The copies of `kind` (any kind when nil) that hold `query`, newest first.
  func entries(matching query: String, kind: ClipboardEntry.Kind? = nil) -> [ClipboardEntry] {
    entries.filter { entry in (kind == nil || entry.kind == kind) && entry.matches(query) }
  }

  /// Drops the copies made before `date`. The list is newest first, so only its end is looked at.
  func removeCopies(before date: Date) {
    guard let oldest = entries.last, oldest.date < date else { return }
    let kept = entries.prefix { $0.date >= date }.count
    for entry in entries[kept...] { thumbnails[entry.id] = nil }
    entries.removeLast(entries.count - kept)
  }

  /// Bytes taken by the copied images.
  var imageBytes: Int {
    entries.reduce(0) { total, entry in
      guard case .image(let data, _) = entry.content else { return total }
      return total + data.count
    }
  }

  /// Keeps the limit, then the image budget; the newest copy always stays.
  private func trim() {
    if entries.count > limit {
      for entry in entries[limit...] { thumbnails[entry.id] = nil }
      entries.removeLast(entries.count - limit)
    }
    var bytes = imageBytes
    while bytes > imageBudget, let index = entries.lastIndex(where: \.isImage), index > 0 {
      if case .image(let data, _) = entries[index].content { bytes -= data.count }
      thumbnails[entries[index].id] = nil
      entries.remove(at: index)
    }
  }

  func remove(_ id: UUID) {
    entries.removeAll { $0.id == id }
    thumbnails[id] = nil
  }

  func clear() {
    entries.removeAll()
    thumbnails.removeAll()
  }

  func thumbnail(for entry: ClipboardEntry) -> NSImage? {
    guard case .image(let data, _) = entry.content else { return nil }
    if let cached = thumbnails[entry.id] { return cached }
    let options =
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 96,
      ] as CFDictionary
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    else { return nil }
    let thumbnail = NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2))
    thumbnails[entry.id] = thumbnail
    return thumbnail
  }
}
