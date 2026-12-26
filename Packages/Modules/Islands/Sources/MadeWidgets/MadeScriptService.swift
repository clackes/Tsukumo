// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// What to run of a widget's script. One call, one fresh engine: nothing is kept between
/// calls, so a widget never sees another one.
public enum MadeScriptCall: String, Sendable { case requests, draw, press }

/// Between the app and the `WidgetScripts` helper, which has no access to files, the
/// network or commands.
@objc public protocol MadeScriptXPC {
  /// `input` and the answer are JSON; the second value of the reply is the error.
  func run(_ script: String, call: String, input: String, reply: @escaping @Sendable (String?, String?) -> Void)
}

public enum MadeScriptService {
  public static let name = "dev.local.tsukumo.WidgetScripts"
  /// Longest a call may take: the helper ends itself past it.
  public static let seconds = 2.0
  public static let memoryLimit: UInt64 = 200 << 20
  public static let answerLimit = 65_536
  public static let inputLimit = 1 << 20
}
