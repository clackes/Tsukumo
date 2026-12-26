// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import SystemConfiguration

/// The Mac's address on the local network, from the dynamic store configd keeps
/// (no permission, no network traffic). Read when Monitor's popover or tab opens.
enum NetworkAddress {
  /// The first IPv4 address of the primary interface; `nil` when offline.
  static func primaryIPv4() -> String? {
    guard let store = SCDynamicStoreCreate(nil, "Tsukumo Monitor" as CFString, nil, nil),
      let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
      let interface = global["PrimaryInterface"] as? String,
      let state = SCDynamicStoreCopyValue(store, "State:/Network/Interface/\(interface)/IPv4" as CFString)
        as? [String: Any]
    else { return nil }
    return firstAddress(in: state)
  }

  /// Pure part, for tests: the first usable address in an interface's IPv4 state.
  static func firstAddress(in state: [String: Any]) -> String? {
    (state["Addresses"] as? [String])?.first { !$0.isEmpty && !$0.hasPrefix("169.254.") && $0 != "0.0.0.0" }
  }
}
