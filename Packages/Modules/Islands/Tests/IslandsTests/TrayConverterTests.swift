// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers

@testable import Islands

/// NotchNook Pro's converter, in the Tray.
@Suite("Tray converter")
struct TrayConverterTests {
  private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tsk-convert-\(UUID().uuidString)")

  private func picture(named name: String) throws -> URL {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent(name)
    let image = NSImage(size: NSSize(width: 40, height: 30), flipped: false) { rect in
      NSColor.systemTeal.setFill()
      rect.fill()
      return true
    }
    let tiff = try #require(image.tiffRepresentation)
    try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])).write(to: url)
    return url
  }

  @Test("each kind of file offers what it can become, never what it is")
  func formats() {
    #expect(TrayConverter.formats(for: URL(fileURLWithPath: "/a/photo.png")) == [.jpeg, .heic, .pdf])
    #expect(TrayConverter.formats(for: URL(fileURLWithPath: "/a/photo.jpg")) == [.png, .heic, .pdf])
    #expect(TrayConverter.formats(for: URL(fileURLWithPath: "/a/notes.txt")) == [.pdf])
    #expect(TrayConverter.formats(for: URL(fileURLWithPath: "/a/clip.mov")) == [.mp4])
    #expect(TrayConverter.formats(for: URL(fileURLWithPath: "/a/clip.mp4")).isEmpty)
    #expect(TrayConverter.formats(for: URL(fileURLWithPath: "/a/doc.pdf")).isEmpty)
    #expect(TrayConverter.formats(for: URL(fileURLWithPath: "/a/archive.zip")).isEmpty)
  }

  @Test("a picture becomes JPEG and PDF, under a free name")
  func pictures() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let png = try picture(named: "shot.png")
    let out = folder.appendingPathComponent("out")
    let jpeg = try await TrayConverter.convert(png, to: .jpeg, in: out)
    #expect(jpeg.lastPathComponent == "shot.jpeg")
    let source = try #require(CGImageSourceCreateWithURL(jpeg as CFURL, nil))
    #expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
    let second = try await TrayConverter.convert(png, to: .jpeg, in: out)
    #expect(second.lastPathComponent == "shot 2.jpeg")
    let pdf = try await TrayConverter.convert(png, to: .pdf, in: out)
    let document = try #require(PDFDocument(url: pdf))
    #expect(document.pageCount == 1)
    #expect(document.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 40, height: 30))
  }

  @Test("text becomes A4 pages, as many as it takes")
  func text() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent("long.txt")
    try String(repeating: "A line of plain text for the converter.\n", count: 200).write(
      to: url, atomically: true, encoding: .utf8)
    let pdf = try await TrayConverter.convert(url, to: .pdf, in: folder.appendingPathComponent("out"))
    let document = try #require(PDFDocument(url: pdf))
    #expect(document.pageCount >= 2)
    #expect(document.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 595, height: 842))
    #expect(document.string?.contains("plain text for the converter") == true)
  }

  @Test("a file that is not what its name says fails")
  func unreadable() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let fake = folder.appendingPathComponent("fake.png")
    try Data("not a picture".utf8).write(to: fake)
    await #expect(throws: TrayConverter.Failure.unreadable) {
      try await TrayConverter.convert(fake, to: .jpeg, in: folder)
    }
  }
}
