// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import Islands

@Suite("Downloads widget")
@MainActor
struct DownloadsTests {
  private func progress(_ name: String, total: Int64 = 100) -> Progress {
    let progress = Progress(totalUnitCount: total)
    progress.fileURL = URL(fileURLWithPath: "/Users/me/Downloads/\(name)")
    progress.kind = .file
    progress.fileOperationKind = .downloading
    return progress
  }

  @Test("browsers' temporary extensions are not part of the name")
  func names() {
    #expect(DownloadsModel.finalURL(URL(fileURLWithPath: "/d/a.zip.download")).lastPathComponent == "a.zip")
    #expect(DownloadsModel.finalURL(URL(fileURLWithPath: "/d/b.dmg.crdownload")).lastPathComponent == "b.dmg")
    #expect(DownloadsModel.finalURL(URL(fileURLWithPath: "/d/c.pdf.part")).lastPathComponent == "c.pdf")
    #expect(DownloadsModel.finalURL(URL(fileURLWithPath: "/d/d.pdf")).lastPathComponent == "d.pdf")
  }

  @Test("a download shows while running and stays, renamed, when it finishes")
  func lifecycle() {
    let model = DownloadsModel()
    let running = progress("film.mov.download")
    model.began(running)
    #expect(model.items.count == 1 && model.items[0].name == "film.mov" && model.items[0].fraction == 0)
    running.completedUnitCount = 100
    model.ended(running)
    #expect(model.items.count == 1 && model.items[0].isFinished)
    #expect(model.items[0].url.lastPathComponent == "film.mov")
  }

  @Test("a cancelled download leaves the list; an unknown size has no fraction")
  func cancelled() {
    let model = DownloadsModel()
    let unknown = progress("x.zip", total: -1)
    model.began(unknown)
    #expect(model.items.first?.fraction == nil)
    unknown.cancel()
    model.ended(unknown)
    #expect(model.items.isEmpty)
  }

  @Test("running downloads come first and at most three finished ones are kept")
  func order() {
    let model = DownloadsModel()
    for index in 0..<5 {
      let done = progress("f\(index).zip")
      model.began(done)
      done.completedUnitCount = 100
      model.ended(done)
    }
    let running = progress("live.zip")
    model.began(running)
    #expect(model.items.count == 1 + DownloadsModel.finishedLimit)
    #expect(model.items[0].name == "live.zip" && !model.items[0].isFinished)
    #expect(model.items[1].name == "f4.zip")
  }
}
