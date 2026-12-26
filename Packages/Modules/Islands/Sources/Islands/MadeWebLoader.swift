// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MadeWidgets

/// Reads a widget's data: https GET on the hosts the user allowed, nothing kept, no
/// cookies or credentials, and no redirect to another host.
enum MadeWebLoader {
  static let sizeLimit = 262_144

  static func load(_ url: URL, hosts: [String]) async throws -> JSONValue {
    guard MadeWidgetWeb.allows(url, hosts: hosts) else { throw URLError(.unsupportedURL) }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.urlCredentialStorage = nil
    configuration.urlCache = nil
    configuration.timeoutIntervalForRequest = 15
    configuration.timeoutIntervalForResource = 30
    let session = URLSession(configuration: configuration, delegate: Redirects(hosts: hosts), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let (bytes, response) = try await session.bytes(from: url)
    guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
      throw URLError(.badServerResponse)
    }
    var data = Data()
    for try await byte in bytes {
      data.append(byte)
      guard data.count <= sizeLimit else { throw URLError(.dataLengthExceedsMaximum) }
    }
    if let value = try? JSONValue(data) { return value }
    guard let text = String(bytes: data, encoding: .utf8) else { throw URLError(.cannotDecodeContentData) }
    return .string(text)
  }

  private final class Redirects: NSObject, URLSessionTaskDelegate {
    let hosts: [String]
    init(hosts: [String]) { self.hosts = hosts }

    func urlSession(
      _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
      newRequest request: URLRequest
    ) async -> URLRequest? {
      request.url.map { MadeWidgetWeb.allows($0, hosts: hosts) } == true ? request : nil
    }
  }
}
