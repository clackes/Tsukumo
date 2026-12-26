// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

// swiftlint:disable implicit_optional_initialization
extension EnvironmentValues {
  /// Shows a view a widget asks for (the month, from a clock or a date) where its host
  /// has room: in place of an edge island's pages, under the strip's widgets, in a
  /// popover over the Dock's tile. A second call from the same Dock tile closes it.
  /// `nil` where the host has no room; the widget then does something else.
  @Entry public var showWidgetDetail: ((AnyView) -> Void)? = nil
  /// The detail has the width of a row of widgets (the strip's): side by side rather
  /// than stacked.
  @Entry public var widgetDetailIsWide = false
}
// swiftlint:enable implicit_optional_initialization
