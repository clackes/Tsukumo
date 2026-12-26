// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AVFoundation
import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

/// What a file in the Tray can become (NotchNook Pro's converter).
enum TrayFormat: String, CaseIterable, Sendable {
  case png, jpeg, heic, pdf, mp4

  var title: String {
    switch self {
    case .png: "PNG"
    case .jpeg: "JPEG"
    case .heic: "HEIC"
    case .pdf: "PDF"
    case .mp4: "MP4"
    }
  }

  var type: UTType {
    switch self {
    case .png: .png
    case .jpeg: .jpeg
    case .heic: .heic
    case .pdf: .pdf
    case .mp4: .mpeg4Movie
    }
  }
}

/// Converts on the Mac, with the system's own frameworks: pictures with ImageIO, text to
/// PDF pages with Core Text, films with AVFoundation. The new file goes into Tsukumo's
/// caches and joins the Tray, so no folder of the user's is written to.
enum TrayConverter {
  enum Failure: Error, Equatable {
    case unreadable, unwritable
  }

  static var folder: URL {
    let caches =
      FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return caches.appendingPathComponent("Tsukumo/Tray", isDirectory: true)
  }

  /// A page of text: A4, with 50 pt margins.
  static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
  static let margin: CGFloat = 50

  /// The formats a file can be turned into, never its own.
  static func formats(for url: URL) -> [TrayFormat] {
    guard let type = UTType(filenameExtension: url.pathExtension) else { return [] }
    let choices: [TrayFormat]
    if type.conforms(to: .image), type != .pdf {
      choices = [.png, .jpeg, .heic, .pdf]
    } else if type.conforms(to: .movie) || type.conforms(to: .audiovisualContent) && !type.conforms(to: .audio) {
      choices = [.mp4]
    } else if type.conforms(to: .text) || type.conforms(to: .rtf) {
      choices = [.pdf]
    } else {
      choices = []
    }
    return choices.filter { !type.conforms(to: $0.type) }
  }

  /// "Name.ext", or "Name 2.ext" when taken.
  static func output(for url: URL, format: TrayFormat, in folder: URL) -> URL {
    let base = url.deletingPathExtension().lastPathComponent
    let ext = format.type.preferredFilenameExtension ?? format.rawValue
    var candidate = folder.appendingPathComponent(base).appendingPathExtension(ext)
    var number = 2
    while FileManager.default.fileExists(atPath: candidate.path) {
      candidate = folder.appendingPathComponent("\(base) \(number)").appendingPathExtension(ext)
      number += 1
    }
    return candidate
  }

  static func convert(_ url: URL, to format: TrayFormat, in folder: URL = folder) async throws -> URL {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let target = output(for: url, format: format, in: folder)
    let type = UTType(filenameExtension: url.pathExtension)
    switch format {
    case .mp4:
      try await film(url, to: target)
    case .pdf where type?.conforms(to: .image) == true:
      try pictureDocument(url, to: target)
    case .pdf:
      try textDocument(url, to: target)
    case .png, .jpeg, .heic:
      try picture(url, to: target, type: format.type)
    }
    return target
  }

  private static func picture(_ url: URL, to target: URL, type: UTType) throws {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw Failure.unreadable }
    guard let destination = CGImageDestinationCreateWithURL(target as CFURL, type.identifier as CFString, 1, nil)
    else { throw Failure.unwritable }
    let options = [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary
    CGImageDestinationAddImage(destination, image, options)
    guard CGImageDestinationFinalize(destination) else { throw Failure.unwritable }
  }

  /// One page the size of the picture.
  private static func pictureDocument(_ url: URL, to target: URL) throws {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw Failure.unreadable }
    var box = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    guard let context = CGContext(target as CFURL, mediaBox: &box, nil) else { throw Failure.unwritable }
    context.beginPDFPage(nil)
    context.draw(image, in: box)
    context.endPDFPage()
    context.closePDF()
  }

  /// Plain text or RTF, laid out on as many A4 pages as it takes.
  private static func textDocument(_ url: URL, to target: URL) throws {
    guard let text = try? NSAttributedString(url: url, options: [:], documentAttributes: nil) else {
      throw Failure.unreadable
    }
    let styled = NSMutableAttributedString(attributedString: text)
    let whole = NSRange(location: 0, length: styled.length)
    styled.enumerateAttribute(.font, in: whole) { value, range, _ in
      if value == nil { styled.addAttribute(.font, value: NSFont.systemFont(ofSize: 12), range: range) }
    }
    var box = page
    guard let context = CGContext(target as CFURL, mediaBox: &box, nil) else { throw Failure.unwritable }
    let setter = CTFramesetterCreateWithAttributedString(styled)
    let frame = CGPath(rect: page.insetBy(dx: margin, dy: margin), transform: nil)
    var start = 0
    repeat {
      context.beginPDFPage(nil)
      let laid = CTFramesetterCreateFrame(setter, CFRange(location: start, length: 0), frame, nil)
      CTFrameDraw(laid, context)
      let visible = CTFrameGetVisibleStringRange(laid)
      context.endPDFPage()
      guard visible.length > 0 else { break }
      start += visible.length
    } while start < styled.length
    context.closePDF()
  }

  private static func film(_ url: URL, to target: URL) async throws {
    let asset = AVURLAsset(url: url)
    guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
      throw Failure.unreadable
    }
    try await session.export(to: target, as: .mp4)
  }
}
