// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Testing

@testable import ModuleKit

@Suite("Meeting links")
struct MeetingLinkTests {
  @Test("Meet, Zoom, Teams and Webex are found in the URL, the location or the notes")
  func known() {
    #expect(
      MeetingLink.url(in: [nil, "Room 3", "Join: https://meet.google.com/abc-defg-hij thanks"])?.absoluteString
        == "https://meet.google.com/abc-defg-hij")
    #expect(MeetingLink.url(in: ["https://us02web.zoom.us/j/123456?pwd=x"])?.host == "us02web.zoom.us")
    #expect(
      MeetingLink.url(in: ["<https://teams.microsoft.com/l/meetup-join/19%3ameeting>"])?.host == "teams.microsoft.com")
    #expect(
      MeetingLink.url(in: ["Webex: https://acme.webex.com/meet/jdoe"])?.absoluteString
        == "https://acme.webex.com/meet/jdoe")
    #expect(MeetingLink.url(in: ["https://acme.webex.com/acme/j.php?MTID=m123"])?.host == "acme.webex.com")
  }

  @Test("other links, plain http and look-alike hosts are left alone")
  func unknown() {
    #expect(MeetingLink.url(in: ["https://example.com/meet", "http://meet.google.com/abc-defg-hij"]) == nil)
    #expect(MeetingLink.url(in: ["https://meet.google.com.evil.example/abc"]) == nil)
    #expect(MeetingLink.url(in: ["https://acme.webex.com.evil.example/meet/x"]) == nil)
    #expect(MeetingLink.url(in: ["https://acme.webex.com/"]) == nil)
    #expect(MeetingLink.url(in: []) == nil)
  }
}
