// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Testing

@testable import Clipboard

@Suite("URL cleaner")
struct URLCleanerTests {
  @Test("global trackers and every utm_ name go; the rest of the link stays as written")
  func global() {
    let result = URLCleaner.clean("https://example.com/a%20b?id=7&utm_source=x&UTM_Medium=y&fbclid=z#part")
    #expect(result?.url == "https://example.com/a%20b?id=7#part")
    #expect(result?.removed == ["utm_source", "utm_medium", "fbclid"])
  }

  @Test("site rules apply only on their site and its subdomains")
  func sites() {
    let youtube = URLCleaner.clean("https://www.youtube.com/watch?v=abc&si=share&t=42")
    #expect(youtube?.url == "https://www.youtube.com/watch?v=abc&t=42")
    #expect(URLCleaner.clean("https://x.com/user/status/1?s=20&t=abc")?.url == "https://x.com/user/status/1")
    #expect(URLCleaner.clean("https://example.com/?si=keep")?.removed == [])
  }

  @Test("encoded names are caught; an emptied query loses its question mark")
  func encoded() {
    #expect(URLCleaner.clean("https://example.com/p?%75tm_source=a")?.url == "https://example.com/p")
    let reddit = URLCleaner.clean("https://www.reddit.com/r/x?%24deep_link=true&q=1")
    #expect(reddit?.url == "https://www.reddit.com/r/x?q=1")
  }

  @Test("text that is not a single web link is not a link")
  func notLinks() {
    #expect(URLCleaner.clean("see https://example.com?utm_source=a") == nil)
    #expect(URLCleaner.clean("ftp://example.com/?utm_source=a") == nil)
    #expect(URLCleaner.clean("hello") == nil)
    #expect(URLCleaner.clean("  https://example.com/  ")?.url == "https://example.com/")
  }

  @Test("only a copy that is just a link is rewritten")
  func rewrite() {
    #expect(URLCleaner.canRewrite(types: ["public.utf8-plain-text", "public.url", "com.example.private-note"]))
    #expect(URLCleaner.canRewrite(types: ["public.utf8-plain-text", "public.html"]))
    #expect(!URLCleaner.canRewrite(types: ["public.utf8-plain-text", "public.png"]))
    #expect(!URLCleaner.canRewrite(types: ["public.utf8-plain-text", "public.file-url"]))
    #expect(!URLCleaner.canRewrite(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
    #expect(!URLCleaner.canRewrite(types: []))
  }
}
