// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MadeWidgets
import Testing
import WidgetScripts

@testable import Islands

/// The script engine of the helper, in this process.
struct EngineRunner: MadeScriptRunner {
  func run(_ script: String, call: MadeScriptCall, input: String) async throws -> String {
    try MadeScriptEngine.run(script, call: call, input: input)
  }
}

enum MadeSamples {
  static let water = """
    const widget = {
      start: { glasses: 0 },
      press(action, w) { w.state.glasses += action === "more" ? 1 : -1; return { state: w.state }; },
      draw(w) {
        const n = w.state.glasses;
        return { row: [{ gauge: n / 8, label: n + "/8" }, { button: "Bevuto", press: "more" }] };
      }
    };
    """
  static let weather = """
    const widget = {
      sample: { weather: { t: 6 } },
      requests(w) { return { weather: "https://api.example.com/now" }; },
      draw(w) { return { text: w.data.weather ? w.data.weather.t + "°" : "–", style: "big" }; }
    };
    """

  static func widget(_ script: String, _ changes: [String: JSONValue] = [:]) throws -> MadeWidget {
    let fields: [String: JSONValue] = [
      "id": "water", "name": "Acqua", "symbol": "drop.fill", "tint": "#3B9DFF", "sizes": ["2x1"],
      "script": .string(script),
    ]
    return try MadeWidget(.object(fields.merging(changes) { $1 }))
  }
}

@Suite("Widgets made by Claude: format and script")
struct MadeWidgetFormatTests {
  @Test("a widget survives being saved")
  func saving() throws {
    let widget = try MadeSamples.widget(MadeSamples.weather, ["hosts": ["API.example.com"], "refreshMinutes": 30])
    #expect(widget.hosts == ["api.example.com"])
    #expect(try JSONDecoder().decode(MadeWidget.self, from: JSONEncoder().encode(widget)) == widget)
  }

  @Test(
    "what is not a widget is refused",
    arguments: [
      ["id": "../x"], ["id": "A b"], ["sizes": ["3x3"]], ["sizes": []], ["tint": "red"], ["name": "a\nb"],
      ["extra": true], ["refreshMinutes": 1], ["hosts": ["localhost"]], ["hosts": ["192.168.1.1"]],
      ["hosts": ["nas.local"]], ["hosts": ["https://a.com"]], ["hosts": ["a.com"], "refreshMinutes": 5],
      ["shortcuts": ["--help"]], ["script": ""], ["script": .string(String(repeating: "x", count: 40_000))],
    ] as [[String: JSONValue]])
  func refused(changes: [String: JSONValue]) {
    #expect(throws: MadeWidgetProblem.self) { try MadeSamples.widget(MadeSamples.water, changes) }
  }

  @Test("only https addresses on the hosts named are read")
  func addresses() throws {
    let allows = { (text: String) in
      URL(string: text).map { MadeWidgetWeb.allows($0, hosts: ["api.example.com"]) } ?? false
    }
    #expect(allows("https://api.example.com/a?b=1") && allows("https://API.example.com:443/"))
    for address in [
      "http://api.example.com", "https://example.com", "https://api.example.com.evil.com",
      "https://a:b@api.example.com",
      "https://api.example.com:8443", "file:///etc/hosts", "https://api.example.com@evil.com",
    ] { #expect(!allows(address), "\(address)") }
  }

  @Test("a mistake in the pieces says where it is")
  func pieces() throws {
    func problem(_ json: JSONValue) -> String {
      do { _ = try MadeNode(json); return "" } catch { return error.localizedDescription }
    }
    #expect(problem(["column": ["a", ["text": "b", "colour": "red"]]]).contains("draw.column[1].text"))
    #expect(problem(["gauge": "half"]).contains("0 to 1"))
    #expect(problem(["text": "a", "bar": 1]).contains("exactly one"))
    #expect(problem(["link": "a", "url": "javascript:alert(1)"]).contains("https"))
    #expect(problem(.null) != "")
    #expect(problem(["column": .array(Array(repeating: "a", count: 100))]).contains("at most"))
    // A piece left out with `condition && piece`.
    #expect(try MadeNode(["row": [false, .null, "a"]]).children.count == 1)
    #expect(try MadeNode(["button": "", "symbol": "plus", "press": "more"]).presses == ["more"])
  }

  @Test("the engine has the language and nothing else")
  func closed() async throws {
    let script = try MadeScript(
      widget: MadeSamples.widget(
        """
        const names = ["fetch", "XMLHttpRequest", "require", "process", "console", "setTimeout", "window", "document",
          "importScripts", "WebSocket", "load", "readFile", "print", "__input"];
        const found = names.filter((name) => typeof globalThis[name] !== "undefined");
        const widget = { draw(w) { return { text: found.join() || "none" }; } };
        """), runner: EngineRunner())
    #expect(try await script.draw(.wide, state: [:]) == .text("none", .body, .primary, lines: 1))
  }

  @Test("state starts from the script's, press changes it, and errors have their line")
  func calls() async throws {
    let script = MadeScript(widget: try MadeSamples.widget(MadeSamples.water), runner: EngineRunner())
    let once = try await script.press("more", state: [:])
    let twice = try await script.press("more", state: once.state)
    #expect(twice.state["glasses"]?.number == 2 && twice.shortcut == nil)
    let broken = MadeScript(
      widget: try MadeSamples.widget("const widget = {\n draw(w) {\n return w.data.a.b; } };"), runner: EngineRunner())
    await #expect { try await broken.draw(.wide, state: [:]) } throws: { $0.localizedDescription.contains("line 3") }
    let none = MadeScript(widget: try MadeSamples.widget("let x = 1;"), runner: EngineRunner())
    await #expect { try await none.draw(.wide, state: [:]) } throws: {
      $0.localizedDescription.contains("const widget")
    }
  }

  @Test("a press runs only the shortcuts named, and keeps the state small")
  func presses() async throws {
    let press = { (answer: String, names: [JSONValue]) in
      let widget = try MadeSamples.widget(
        "const widget = { press() { return \(answer); }, draw(w) { return 'a'; } };", ["shortcuts": .array(names)])
      return try await MadeScript(widget: widget, runner: EngineRunner()).press("a", state: [:])
    }
    #expect(try await press("{ shortcut: 'Luci' }", ["Luci"]).shortcut == "Luci")
    await #expect(throws: MadeWidgetProblem.self) { try await press("{ shortcut: 'Altro' }", ["Luci"]) }
    await #expect(throws: MadeWidgetProblem.self) { try await press("{ glasses: 1 }", []) }
    await #expect(throws: MadeWidgetProblem.self) { try await press("{ state: { a: 'x'.repeat(20000) } }", []) }
  }

  @Test("data nested without end is refused, from a script or a site, and brackets in a text are not nesting")
  func nesting() async throws {
    let deep = { (levels: Int) in
      Data((String(repeating: "[", count: levels) + String(repeating: "]", count: levels)).utf8)
    }
    #expect(throws: Never.self) { try JSONValue(deep(JSONValue.depthLimit)) }
    #expect(throws: MadeWidgetProblem.self) { try JSONValue(deep(JSONValue.depthLimit + 1)) }
    #expect(throws: MadeWidgetProblem.self) {
      try JSONValue(Data(#"{"a":{"b":\#(String(repeating: "[", count: 400))"#.utf8))
    }
    let wide = "[\"\u{2200}\"," + String(repeating: "[", count: 400) + String(repeating: "]", count: 401)
    #expect(throws: MadeWidgetProblem.self) { try JSONValue(try #require(wide.data(using: .utf16LittleEndian))) }
    let text = String(repeating: "[", count: 400) + #"\"{"#
    #expect(try JSONValue(JSONValue.string(text).data) == .string(text))
    // On a background task, where the app reads a script's answer.
    let script =
      "const widget = { press() { let s = {}; for (let i = 0; i < 400; i++) s = { s }; return { state: s }; }, "
      + "draw() { return { text: 'a' }; } };"
    let made = MadeScript(widget: try MadeSamples.widget(script), runner: EngineRunner())
    await #expect(throws: MadeWidgetProblem.self) { try await made.press("go", state: [:]) }
  }

  @Test("requests outside the hosts are refused")
  func requests() async throws {
    let ask = { (hosts: [JSONValue]) in
      let widget = try MadeSamples.widget(MadeSamples.weather, ["hosts": .array(hosts)])
      return try await MadeScript(widget: widget, runner: EngineRunner()).requests(state: [:])
    }
    #expect(try await ask(["api.example.com"])["weather"]?.host() == "api.example.com")
    await #expect(throws: MadeWidgetProblem.self) { try await ask(["example.com"]) }
  }
}
