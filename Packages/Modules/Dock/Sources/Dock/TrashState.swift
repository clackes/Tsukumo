// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Darwin
import Foundation

/// Whether the Trash holds anything, without Full Disk Access (spike D4, SPIKES.md 34):
/// listing `~/.Trash` is denied, but its entry count is not. Finder's `.DS_Store` does
/// not count. `~/.Trash` cannot be watched without the permission either, so callers
/// read this on events (the dock appears, the pointer enters, Finder comes and goes).
enum TrashState {
  static var url: URL {
    URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".Trash")
  }

  static func isFull(at url: URL = TrashState.url) -> Bool {
    guard let count = entryCount(at: url.path) else { return false }
    var info = stat()
    let hasStore = lstat(url.appendingPathComponent(".DS_Store").path, &info) == 0
    return count - (hasStore ? 1 : 0) > 0
  }

  /// `getattrlist(ATTR_DIR_ENTRYCOUNT)`: the number of entries, nil if it fails.
  static func entryCount(at path: String) -> Int? {
    var request = attrlist(
      bitmapcount: u_short(ATTR_BIT_MAP_COUNT), reserved: 0, commonattr: 0, volattr: 0,
      dirattr: attrgroup_t(ATTR_DIR_ENTRYCOUNT), fileattr: 0, forkattr: 0)
    // The reply: its own length, then the count.
    var reply: (UInt32, UInt32) = (0, 0)
    let result = withUnsafeMutableBytes(of: &reply) { buffer in
      getattrlist(path, &request, buffer.baseAddress, buffer.count, 0)
    }
    return result == 0 ? Int(reply.1) : nil
  }
}
