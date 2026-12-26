// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import JavaScriptCore
import MadeWidgets

/// Runs one call of a widget's script in a new JavaScript engine. The language alone:
/// JavaScriptCore gives a script no files, network, timers or page, and nothing is added.
/// It has no limit of its own on time: the helper process around it does (see `Watchdog`).
public enum MadeScriptEngine {
  public static func run(_ script: String, call: MadeScriptCall, input: String) throws -> String {
    guard let context = JSContext(virtualMachine: JSVirtualMachine()) else {
      throw MadeWidgetProblem("The script engine did not start.")
    }
    var failure: String?
    context.exceptionHandler = { _, error in
      guard failure == nil else { return }
      let line = error?.objectForKeyedSubscript("line")?.toInt32() ?? 0
      failure = (error?.toString() ?? "Unknown error") + (line > 0 ? " (line \(line))" : "")
    }
    // Parts of the engine no widget needs.
    context.evaluateScript("delete globalThis.WebAssembly; delete globalThis.console;")
    context.evaluateScript(script)
    if let failure { throw MadeWidgetProblem("The script does not run: \(failure)") }
    context.setObject(input, forKeyedSubscript: "__input" as NSString)
    let answer = context.evaluateScript(driver(call))
    if let failure { throw MadeWidgetProblem("\(call.rawValue)() failed: \(failure)") }
    guard let answer, answer.isString, let text = answer.toString() else {
      throw MadeWidgetProblem("\(call.rawValue)() returned nothing that can be read.")
    }
    guard text.utf8.count <= MadeScriptService.answerLimit else {
      throw MadeWidgetProblem("\(call.rawValue)() returned too much.")
    }
    return text
  }

  /// `widget` may be declared with const: only another script in the same engine sees it.
  /// The state starts from `start`, so a widget changed later finds its new fields; a
  /// preview draws `sample` in place of the data.
  private static func driver(_ call: MadeScriptCall) -> String {
    let body =
      switch call {
      case .requests: "return widget.requests ? widget.requests(w) : {};"
      case .draw: "return widget.draw(w);"
      case .press:
        """
        const answer = (widget.press ? widget.press(w.action, w) : null) ?? {};
        return { state: w.state, ...answer };
        """
      }
    return """
      JSON.stringify((() => {
        if (typeof widget !== "object" || typeof widget.draw !== "function")
          throw new Error("define const widget = { draw(w) { ... } }");
        const w = JSON.parse(__input);
        w.state = { ...(widget.start ?? {}), ...w.state };
        if (w.preview) w.data = widget.sample ?? {};
        \(body)
      })() ?? null)
      """
  }
}
