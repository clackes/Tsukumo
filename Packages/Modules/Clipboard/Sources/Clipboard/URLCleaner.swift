// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-FileCopyrightText: 2026 Vorssaint
// SPDX-License-Identifier: GPL-3.0-only

// Tracker removal for copied links. The parameter lists, the per-site rules and the
// "is this pasteboard only a link?" check follow Vorssaint's URLCleaning
// (GPL-3.0-or-later); see Docs/RESEARCH-VORSSAINT.md.

import Foundation
import UniformTypeIdentifiers

enum URLCleaner {
  /// A cleaned link and the names taken out of it.
  struct Result: Equatable, Sendable {
    let url: String
    let removed: [String]
  }

  /// Trackers no site needs. Every `utm_` name goes too, by prefix.
  static let trackers: Set<String> = [
    "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid",
    "mc_cid", "mc_eid", "igshid", "twclid", "ttclid", "li_fat_id",
    "mkt_tok", "_hsenc", "_hsmi", "__twitter_impression",
    "fb_action_ids", "fb_action_types", "fb_source", "mibextid",
  ]

  /// Trackers only one site uses: `si` is a share token on YouTube but a real
  /// parameter elsewhere, `t` is a tracker on X but the playback time on YouTube.
  /// Keys match the host or any of its subdomains.
  static let siteTrackers: [String: Set<String>] = [
    "youtube.com": ["si", "pp", "feature", "kw"],
    "youtu.be": ["si", "pp", "feature", "kw"],
    "twitter.com": ["s", "t", "cn", "src", "refsrc", "ref_src", "ref_url"],
    "x.com": ["s", "t", "cn", "src", "refsrc", "ref_src", "ref_url"],
    "instagram.com": ["igsh"],
    "spotify.com": ["si"],
    "reddit.com": [
      "correlation_id", "ref_campaign", "ref_source", "rdt", "share_id",
      "_branch_match_id", "$deep_link", "$3p", "$original_url",
    ],
    "tiktok.com": [
      "u_code", "preview_pb", "_d", "_t", "_r", "timestamp", "user_id", "share_app_name", "share_iid",
    ],
    "bilibili.com": [
      "spm_id_from", "from_spmid", "from_source", "share_source", "share_from", "share_medium", "share_plat",
      "share_tag", "share_session_id", "msource", "refer_from", "seid", "unique_k", "vd_source", "plat_id",
      "buvid", "bbid", "up_id", "is_story_h5", "timestamp", "ts", "visit_id", "session_id", "broadcast_type",
      "is_room_feed",
    ],
    "xiaohongshu.com": [
      "xhsshare", "author_share", "xsec_source", "share_from_user_hidden", "shareredid", "share_id", "exsource",
      "app_version", "app_platform", "apptime", "appuid",
    ],
  ]

  /// Nil when the text is not a single web link. The query is cut from the original
  /// text, so escapes and everything that is kept stay exactly as they were.
  static func clean(_ text: String) -> Result? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.contains(where: \.isWhitespace), let components = URLComponents(string: trimmed),
      let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
      let host = components.host, components.url != nil
    else { return nil }

    let scalars = trimmed.unicodeScalars
    let fragmentStart = scalars.firstIndex(of: "#") ?? scalars.endIndex
    guard let queryStart = scalars[..<fragmentStart].firstIndex(of: "?") else {
      return Result(url: trimmed, removed: [])
    }
    let names = trackers(for: host)
    var removed: [String] = []
    let kept = scalars[scalars.index(after: queryStart)..<fragmentStart]
      .split(separator: "&", omittingEmptySubsequences: false)
      .filter { pair in
        let name = decodedName(of: pair).lowercased()
        guard names.contains(name) || name.hasPrefix("utm_") else { return true }
        if !removed.contains(name) { removed.append(name) }
        return false
      }
    guard !removed.isEmpty else { return Result(url: trimmed, removed: []) }
    let query = kept.isEmpty ? "" : "?" + kept.map { String($0) }.joined(separator: "&")
    return Result(url: String(scalars[..<queryStart]) + query + String(scalars[fragmentStart...]), removed: removed)
  }

  static func trackers(for host: String) -> Set<String> {
    let host = host.lowercased()
    return siteTrackers.reduce(into: trackers) { names, site in
      if host == site.key || host.hasSuffix("." + site.key) { names.formUnion(site.value) }
    }
  }

  /// The name half of a `name=value` pair, decoded, so `%75tm_source` is still caught.
  private static func decodedName(of pair: Substring.UnicodeScalarView) -> String {
    let raw = String(pair.prefix { $0 != "=" })
    guard raw.contains("%") else { return raw }
    return raw.removingPercentEncoding ?? raw
  }

  // MARK: Rewriting the clipboard

  /// Whether the copy is only a link, so writing the cleaned link back loses nothing.
  /// A link next to an image, a file or a document is that item's text fallback (a
  /// browser's Copy Image also carries the address), and secrets are left alone.
  static func canRewrite(types: [String]) -> Bool {
    !types.isEmpty && types.allSatisfy(survivesRewrite)
  }

  private static let plainTypes: Set<String> = [
    "public.utf8-plain-text", "public.url", "public.url-name", "NSStringPboardType", "NSURLPboardType",
    "com.apple.linkpresentation.metadata",
  ]
  private static let refusedTypes: Set<String> = [
    "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType",
    "NSFilenamesPboardType", "com.apple.NSFilePromiseItemMetaData", "Apple files promise pasteboard type",
  ]

  private static func survivesRewrite(_ rawValue: String) -> Bool {
    if plainTypes.contains(rawValue) { return true }
    if refusedTypes.contains(rawValue) { return false }
    // Undeclared names are an app's private notes about the copy (the source page,
    // a message reference); real content always comes with a declared type too.
    guard let type = UTType(rawValue), type.isDeclared else { return true }
    if type.conforms(to: .fileURL) { return false }
    return type.conforms(to: .text) || type.conforms(to: .url) || type.conforms(to: .rtfd)
      || type.conforms(to: .flatRTFD)
  }
}
