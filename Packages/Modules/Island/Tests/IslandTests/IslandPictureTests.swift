// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Island

/// NotchNook's GIF beside the notch: frames decoded once, played by Core Animation.
@Suite("Picture beside the notch")
@MainActor
struct IslandPictureTests {
  /// A GIF of `delays.count` frames, each a different grey, 64 px square.
  private static func gif(delays: [Double]) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("tsk-\(UUID().uuidString).gif")
    let destination = try #require(
      CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, delays.count, nil))
    for (index, delay) in delays.enumerated() {
      let context = try #require(
        CGContext(
          data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.setFillColor(CGColor(gray: Double(index) / Double(max(delays.count, 1)), alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
      let image = try #require(context.makeImage())
      let properties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary
      CGImageDestinationAddImage(destination, image, properties)
    }
    #expect(CGImageDestinationFinalize(destination))
    return url
  }

  @Test("each frame keeps its delay; a delay too short reads as 0.1 s")
  func frames() throws {
    let url = try Self.gif(delays: [0.1, 0.2, 0.01])
    defer { try? FileManager.default.removeItem(at: url) }
    let frames = try #require(PictureFrames(url: url, pixels: 48))
    #expect(frames.images.count == 3)
    #expect(frames.images.allSatisfy { max($0.width, $0.height) <= 48 })
    #expect(frames.durations.map { ($0 * 100).rounded() } == [10, 20, 10])
    #expect(frames.keyTimes.map { ($0 * 100).rounded() } == [0, 25, 75, 100])
  }

  @Test("a file that is not a picture gives nothing")
  func notAPicture() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("tsk-\(UUID().uuidString).gif")
    try Data("not a picture".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(PictureFrames(url: url, pixels: 48) == nil)
    #expect(throws: (any Error).self) { try IslandPictureStore.store(url, in: url.deletingLastPathComponent()) }
  }

  @Test("the chosen picture is copied, in place of the one before")
  func store() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tsk-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = try Self.gif(delays: [0.1, 0.1])
    let second = try Self.gif(delays: [0.1])
    defer {
      try? FileManager.default.removeItem(at: first)
      try? FileManager.default.removeItem(at: second)
    }
    let copy = try IslandPictureStore.store(first, in: folder)
    #expect(copy.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL)
    let next = try IslandPictureStore.store(second, in: folder)
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
    #expect(files == [next.lastPathComponent])
  }

  @Test("the choice is saved like the other indicators")
  func coding() throws {
    let data = try JSONEncoder().encode(IslandPlaybackIndicator.picture)
    #expect(try JSONDecoder().decode(IslandPlaybackIndicator.self, from: data) == .picture)
  }
}
