// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// DockFix's clock options for the clock inside the Dock: its face, seconds, a
/// blinking colon, a leading zero and the text's size. The Dock sets it in the
/// environment; the islands keep the default. The raw values are DockFix's.
public struct DockClockStyle: Codable, Equatable, Sendable {
  public enum Face: String, Codable, CaseIterable, Sendable {
    case digital, dotMatrix
  }

  /// The line under the time: "24 THU" (DockFix's default), the whole date, or none.
  public enum DateStyle: String, Codable, CaseIterable, Sendable {
    case weekdayDay, full, none
  }

  public enum TextSize: String, Codable, CaseIterable, Sendable {
    case small, medium, large

    public var scale: Double {
      switch self {
      case .small: 0.82
      case .medium: 1
      case .large: 1.18
      }
    }
  }

  public var face = Face.digital
  public var seconds = false
  public var blinkColon = false
  public var leadingZero = false
  public var textSize = TextSize.medium
  public var dateStyle = DateStyle.weekdayDay

  public init() {}

  /// Keys missing in older saves keep their default; unknown values too.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    face = (try? container.decodeIfPresent(Face.self, forKey: .face)) ?? .digital
    seconds = (try? container.decodeIfPresent(Bool.self, forKey: .seconds)) ?? false
    blinkColon = (try? container.decodeIfPresent(Bool.self, forKey: .blinkColon)) ?? false
    leadingZero = (try? container.decodeIfPresent(Bool.self, forKey: .leadingZero)) ?? false
    textSize = (try? container.decodeIfPresent(TextSize.self, forKey: .textSize)) ?? .medium
    dateStyle = (try? container.decodeIfPresent(DateStyle.self, forKey: .dateStyle)) ?? .weekdayDay
  }

  /// Something changes every second: the clock redraws each second, otherwise each minute.
  public var ticksEverySecond: Bool { seconds || blinkColon }

  /// The time as the digital face writes it, in the locale's 12 or 24 hours.
  public func time(_ date: Date, locale: Locale = .autoupdatingCurrent) -> String {
    var style = Date.FormatStyle(locale: locale)
      .hour(leadingZero ? .twoDigits(amPM: .abbreviated) : .defaultDigits(amPM: .abbreviated))
      .minute(.twoDigits)
    if seconds { style = style.second(.twoDigits) }
    return date.formatted(style)
  }

  /// The blinking colon is lit on even seconds.
  public func colonLit(at date: Date) -> Bool {
    !blinkColon || Int(date.timeIntervalSinceReferenceDate.rounded(.down)) % 2 == 0
  }
}

extension EnvironmentValues {
  @Entry public var dockClockStyle = DockClockStyle()
}
