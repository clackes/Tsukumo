// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// A short notice beside the notch (DESIGN.md §2.1.2): a module asks the Island to
/// show it for a few seconds, like a calendar reminder. With the Island off nobody
/// listens and nothing happens; the sender keeps its own fallback (a sound).
public struct NotchAlert: Sendable, Equatable {
  public enum Tint: Sendable, Equatable {
    case orange, green, blue, red, purple
  }

  /// A button on the card the Island shows for an alert that has some, as NotchNook's
  /// cards under the notch ("Timer finished" with Repeat and Stop). The press comes back
  /// to the sender as a `NotchAlertResponse` on `.notchAlertResponses`.
  public struct Action: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let symbol: String
    /// Filled with the alert's tint; the others are plain.
    public let isPrimary: Bool

    public init(id: String, title: String, symbol: String, isPrimary: Bool = false) {
      self.id = id
      self.title = title
      self.symbol = symbol
      self.isPrimary = isPrimary
    }
  }

  /// Ties a response to its alert.
  public let id: UUID
  public let symbol: String
  /// A few characters at most: it sits in the 52 pt beside the notch.
  public let short: String
  /// The whole notice, for VoiceOver.
  public let title: String
  public let tint: Tint
  /// None: "Done" beside the notch. Some: a card under it with these buttons.
  public let actions: [Action]

  public init(
    id: UUID = UUID(), symbol: String, short: String, title: String, tint: Tint, actions: [Action] = []
  ) {
    self.id = id
    self.symbol = symbol
    self.short = short
    self.title = title
    self.tint = tint
    self.actions = actions
  }
}

/// The button pressed on an alert's card, back to the module that sent the alert.
public struct NotchAlertResponse: Sendable, Equatable {
  public let alertID: UUID
  public let actionID: String

  public init(alertID: UUID, actionID: String) {
    self.alertID = alertID
    self.actionID = actionID
  }
}

extension EventChannel where Payload == NotchAlert {
  /// Notices for the notch. A short buffer: a few may arrive together.
  public static var notchAlerts: EventChannel<NotchAlert> {
    EventChannel("notch.alerts", buffering: .newest(4))
  }
}

extension EventChannel where Payload == NotchAlertResponse {
  /// Buttons pressed on the Island's alert cards.
  public static var notchAlertResponses: EventChannel<NotchAlertResponse> {
    EventChannel("notch.alertResponses", buffering: .newest(4))
  }
}
