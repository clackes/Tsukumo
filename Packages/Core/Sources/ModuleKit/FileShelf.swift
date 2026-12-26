// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// A file parked on a shelf: the notch island's Shelf, the edge islands' Tray.
public struct ShelfItem: Identifiable, Equatable, Sendable {
  public let id: UUID
  public let url: URL

  public init(url: URL, id: UUID = UUID()) {
    self.id = id
    self.url = url
  }
}

/// The shelves' rules, shared by the Island and the edge islands.
public enum Shelf {
  public static let limit = 12

  /// Appends at the end without duplicates; beyond the limit the oldest drop out.
  public static func adding(_ urls: [URL], to items: [ShelfItem], limit: Int = Shelf.limit) -> [ShelfItem] {
    var result = items
    var known = Set(items.map { $0.url.standardizedFileURL })
    for url in urls where url.isFileURL {
      guard known.insert(url.standardizedFileURL).inserted else { continue }
      result.append(ShelfItem(url: url))
    }
    return Array(result.suffix(max(limit, 0)))
  }

  /// Bookmarks follow the file even if it is moved or renamed.
  public static func bookmarks(for items: [ShelfItem]) -> [Data] {
    items.compactMap { try? $0.url.bookmarkData() }
  }

  /// Discards files that no longer exist.
  public static func items(from bookmarks: [Data]) -> [ShelfItem] {
    bookmarks.compactMap { data in
      var stale = false
      guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale),
        FileManager.default.fileExists(atPath: url.path)
      else { return nil }
      return ShelfItem(url: url)
    }
  }

  /// Opens the system AirDrop picker: there is no API to list the devices. `session`
  /// hears whether the files went.
  @MainActor
  @discardableResult
  public static func airDrop(_ urls: [URL], session: AirDropSession? = nil) -> Bool {
    guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls)
    else { return false }
    service.delegate = session
    service.perform(withItems: urls)
    return true
  }
}

/// Where an AirDrop stands, for the shelf's zone: the system's picker is open, or the
/// files went (a check, for a moment).
public enum AirDropStatus: Equatable, Sendable {
  case idle, choosing, sent

  /// How long the check stays, and how long the picker may stay open before the zone
  /// stops waiting for it (it says nothing if it is just closed, on some systems).
  public static let sentDuration: Duration = .milliseconds(1500)
  public static let choosingLimit: Duration = .seconds(120)
}

/// Follows one AirDrop: the service says whether the files went or not.
@MainActor
public final class AirDropSession: NSObject, NSSharingServiceDelegate {
  private let onEnd: @MainActor (_ sent: Bool) -> Void

  public init(onEnd: @escaping @MainActor (_ sent: Bool) -> Void) {
    self.onEnd = onEnd
  }

  public nonisolated func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
    MainActor.assumeIsolated { onEnd(true) }
  }

  public nonisolated func sharingService(
    _ sharingService: NSSharingService, didFailToShareItems items: [Any], error: any Error
  ) {
    MainActor.assumeIsolated { onEnd(false) }
  }
}
