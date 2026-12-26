// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The folder through which the connector and the app speak. The connector leaves a
/// request; the app takes it away, checks the widget and leaves an answer. Nothing here
/// puts a widget on an island: only the user's Add does.
public struct MadeWidgetExchange: Sendable {
  public struct Request: Codable, Sendable {
    public let widget: MadeWidget
    /// Where Claude was asked to put it: "right", "left" or nil.
    public let place: String?
    public init(widget: MadeWidget, place: String?) {
      self.widget = widget
      self.place = place
    }
  }

  public struct Answer: Codable, Sendable {
    public let problems: [String]
    /// A PNG of the widget in its sizes.
    public let picture: Data?
    public init(problems: [String], picture: Data?) {
      self.problems = problems
      self.picture = picture
    }
  }

  /// What the app tells Claude about the user's widgets.
  public struct Listing: Codable, Sendable {
    public let added: [MadeWidget]
    public let waiting: [MadeWidget]
    public init(added: [MadeWidget], waiting: [MadeWidget]) {
      self.added = added
      self.waiting = waiting
    }
  }

  public enum Failure: Error { case notOpen, noAnswer }

  public let folder: URL
  public init(folder: URL) { self.folder = folder }

  public static var standardFolder: URL {
    (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support"))
      .appending(path: "Tsukumo/Widgets", directoryHint: .isDirectory)
  }

  public var requests: URL { folder.appending(path: "Requests", directoryHint: .isDirectory) }
  public var answers: URL { folder.appending(path: "Answers", directoryHint: .isDirectory) }
  private var listing: URL { folder.appending(path: "Widgets.json") }
  /// Left by the connector the first time Claude uses it.
  private var mark: URL { folder.appending(path: "Connected") }
  private static let sizeLimit = 1 << 20

  public var hasBeenUsed: Bool { FileManager.default.fileExists(atPath: mark.path) }

  // MARK: The connector's side

  public func markUsed() {
    guard !hasBeenUsed else { return }
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? Data().write(to: mark)
  }

  /// Waits for the app: it takes a request in a moment when it is open.
  public func send(_ request: Request, taken: TimeInterval = 4, answered: TimeInterval = 45) throws -> Answer {
    try FileManager.default.createDirectory(at: requests, withIntermediateDirectories: true)
    let name = UUID().uuidString + ".json"
    let file = requests.appending(path: name)
    try JSONEncoder().encode(request).write(to: file, options: .atomic)
    guard Self.wait(taken, until: { !FileManager.default.fileExists(atPath: file.path) }) else {
      try? FileManager.default.removeItem(at: file)
      throw Failure.notOpen
    }
    let reply = answers.appending(path: name)
    guard Self.wait(answered, until: { FileManager.default.fileExists(atPath: reply.path) }) else {
      throw Failure.noAnswer
    }
    defer { try? FileManager.default.removeItem(at: reply) }
    return try JSONDecoder().decode(Answer.self, from: Data(contentsOf: reply))
  }

  private static func wait(_ seconds: TimeInterval, until isDone: () -> Bool) -> Bool {
    let end = Date.now.addingTimeInterval(seconds)
    while !isDone() {
      guard Date.now < end else { return false }
      Thread.sleep(forTimeInterval: 0.1)
    }
    return true
  }

  public func readListing() -> Listing {
    (try? Data(contentsOf: listing)).flatMap { try? JSONDecoder().decode(Listing.self, from: $0) }
      ?? Listing(added: [], waiting: [])
  }

  // MARK: The app's side

  /// The requests folder, made if needed; answers nobody read are cleared.
  public func prepare() {
    try? FileManager.default.removeItem(at: answers)
    for folder in [requests, answers] {
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
  }

  /// Takes the requests away, oldest name first; what cannot be read is dropped.
  public func takeRequests() -> [(name: String, request: Request)] {
    let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
    let files =
      (try? FileManager.default.contentsOfDirectory(at: requests, includingPropertiesForKeys: Array(keys))) ?? []
    return files.sorted { $0.path < $1.path }.compactMap { file in
      guard file.pathExtension == "json", UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil else {
        return nil
      }
      defer { try? FileManager.default.removeItem(at: file) }
      guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true,
        (values.fileSize ?? .max) <= Self.sizeLimit, let data = try? Data(contentsOf: file),
        let request = try? JSONDecoder().decode(Request.self, from: data)
      else { return nil }
      return (file.lastPathComponent, request)
    }
  }

  public func answer(_ name: String, _ answer: Answer) {
    guard let data = try? JSONEncoder().encode(answer) else { return }
    try? data.write(to: answers.appending(path: name), options: .atomic)
  }

  public func write(_ list: Listing) {
    guard let data = try? JSONEncoder().encode(list) else { return }
    try? data.write(to: listing, options: .atomic)
  }
}
