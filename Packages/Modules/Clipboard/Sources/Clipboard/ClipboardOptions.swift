// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import ModuleKit
import Observation
import SwiftUI

/// What the user chose about the history, links and clearing, shared by Settings and the panel tab.
/// Every change is saved through `onChange`.
@MainActor
@Observable
final class ClipboardOptions {
  /// How long a copy stays on the clipboard before Tsukumo clears it.
  enum ClearDelay: Int, Codable, CaseIterable, Sendable {
    case never = 0
    case halfMinute = 30
    case minute = 60
    case fiveMinutes = 300
    case quarterHour = 900

    var duration: Duration? { self == .never ? nil : .seconds(rawValue) }

    var title: LocalizedStringKey {
      switch self {
      case .never: "Never"
      case .halfMinute: "After 30 seconds"
      case .minute: "After 1 minute"
      case .fiveMinutes: "After 5 minutes"
      case .quarterHour: "After 15 minutes"
      }
    }
  }

  /// How many copies the history keeps (NotchNook offers 10 to 1000; this one lives in memory).
  enum HistorySize: Int, Codable, CaseIterable, Sendable {
    case ten = 10
    case thirty = 30
    case fifty = 50
    case hundred = 100
    case twoHundred = 200

    var title: LocalizedStringKey { "\(rawValue) copies" }
  }

  /// How long a copy stays in the history; it always goes when Tsukumo quits.
  enum Retention: Int, Codable, CaseIterable, Sendable {
    case untilQuit = 0
    case hour = 3600
    case day = 86400
    case week = 604_800

    var maxAge: TimeInterval? { self == .untilQuit ? nil : TimeInterval(rawValue) }

    /// Copies made before this are dropped; nil keeps them all.
    func cutoff(now: Date = Date()) -> Date? {
      maxAge.map { now.addingTimeInterval(-$0) }
    }

    var title: LocalizedStringKey {
      switch self {
      case .untilQuit: "Until Tsukumo quits"
      case .hour: "1 hour"
      case .day: "1 day"
      case .week: "1 week"
      }
    }
  }

  var historySize = HistorySize.thirty { didSet { onChange?() } }
  var retention = Retention.untilQuit { didSet { onChange?() } }
  /// Apps, by bundle identifier, whose copies are never kept, on top of Passwords and Keychain Access.
  var ignoredApps: [String] = [] { didSet { onChange?() } }
  /// The menu panel closes once a copy is picked in its Clipboard tab, ready to paste.
  var closesAfterCopy = false { didSet { onChange?() } }
  /// The Clipboard tab opens with the cursor in its search field.
  var searchesOnOpen = false { didSet { onChange?() } }
  /// Copied links lose their trackers as soon as they are copied.
  var cleansLinks = false { didSet { onChange?() } }
  var clearDelay = ClearDelay.never { didSet { onChange?() } }
  /// The clipboard is emptied when the screen locks.
  var clearsOnLock = false { didSet { onChange?() } }
  /// Pastes the copy's text without formatting.
  var plainPasteHotkey: Hotkey? { didSet { onChange?() } }
  /// Why the shortcut could not be registered, if it could not.
  var hotkeyProblem: String?
  @ObservationIgnored var onChange: (() -> Void)?
}
