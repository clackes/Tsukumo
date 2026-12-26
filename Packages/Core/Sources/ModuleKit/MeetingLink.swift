// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The meeting link in a calendar event (its URL, location or notes): Google Meet, Zoom,
/// Microsoft Teams and Webex, NotchNook's "Join" buttons. Only https and only these
/// hosts, so nothing else opens with a click. Shared by the Island and the edge islands.
public enum MeetingLink {
  private static let patterns = [
    #"https://meet\.google\.com/[a-z0-9\-]+"#,
    #"https://[a-z0-9\-]+\.zoom\.us/[jw]/[^\s<>"']+"#,
    #"https://zoom\.us/[jw]/[^\s<>"']+"#,
    #"https://teams\.microsoft\.com/l/meetup-join/[^\s<>"']+"#,
    #"https://teams\.microsoft\.com/meet/[^\s<>"']+"#,
    #"https://teams\.live\.com/meet/[^\s<>"']+"#,
    #"https://[a-z0-9\-]+\.webex\.com/(?:meet|join|wbxmjs|[a-z0-9\-]+/j\.php)[^\s<>"']*"#,
  ]

  /// The first link to a known meeting service in `texts`, in order.
  public static func url(in texts: [String?]) -> URL? {
    for text in texts.compactMap(\.self) {
      for pattern in patterns {
        guard let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { continue }
        if let url = URL(string: String(text[range])) { return url }
      }
    }
    return nil
  }
}
