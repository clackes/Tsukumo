// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MadeWidgets
import ModuleKit
import Testing

@testable import Islands

@Suite("Widgets made by Claude: check, offer, use")
@MainActor
struct MadeWidgetsTests {
  private let folder = FileManager.default.temporaryDirectory.appending(path: "made-" + UUID().uuidString)
  private var exchange: MadeWidgetExchange { MadeWidgetExchange(folder: folder) }

  private func model(_ context: ModuleContext) -> MadeWidgetsModel {
    MadeWidgetsModel(context: context, exchange: exchange, runner: EngineRunner())
  }

  private func check(_ script: String, _ changes: [String: JSONValue] = [:]) async throws -> MadeWidgetCheck.Outcome {
    await MadeWidgetCheck.run(try MadeSamples.widget(script, changes), runner: EngineRunner())
  }

  @Test("good widgets pass, with a picture")
  func passes() async throws {
    let water = try await check(MadeSamples.water)
    #expect(water.problems == [])
    #expect(water.picture?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true)
    #expect(
      try await check(MadeSamples.weather, ["hosts": ["api.example.com"], "sizes": ["1x1", "2x1", "2x2"]]).problems
        == [])
  }

  @Test("cut text, content too tall, dark colors, wrong symbols and broken buttons are found")
  func finds() async throws {
    let draw = { (piece: String) in "const widget = { draw(w) { return \(piece); } };" }
    let found = { (script: String) in try await check(script).problems.joined(separator: "\n") }
    #expect(
      try await found(draw("{ text: 'A sentence that is far too long for a small tile' }")).contains("does not fit"))
    #expect(try await found(draw("{ column: ['a', 'b', 'c', 'd', 'e'] }")).contains("the content does not fit"))
    #expect(try await found(draw("{ text: 'a', color: '#222222' }")).contains("too dark"))
    #expect(try await found(draw("{ symbol: 'not.a.symbol' }")).contains("SF Symbol"))
    #expect(
      try await found("const widget = { press() { return x; }, draw() { return { button: 'Go', press: 'go' }; } };")
        .contains("\"go\""))
    #expect(try await check(MadeSamples.water, ["tint": "#101010"]).problems.count == 1)
    // Drawing without its data.
    let careless = MadeSamples.weather.replacing(
      "w.data.weather ? w.data.weather.t + \"°\" : \"–\"", with: "w.data.weather.t")
    #expect(try await check(careless, ["hosts": ["api.example.com"]]).problems.count == 1)
  }

  @Test("a titled button in a row, under a row with a spacer, is not taken for cut")
  func fits() async throws {
    let script = """
      const widget = { draw(w) { return { column: [
        { row: [{ text: '0 / 8', style: 'big' }, { spacer: true }, { text: '6°' }] }, { bar: 0.5 },
        { row: [{ button: 'Drunk', symbol: 'plus', press: 'more' }, { button: '', symbol: 'play.fill', press: 'go' }] }
      ] }; }, press(action, w) { return { state: w.state }; } };
      """
    #expect(try await check(script, ["sizes": ["2x2", "4x2"]]).problems == [])
  }

  @Test("from Claude's request to the catalog, a change that keeps the state, and removal")
  func wholePath() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let context = try TestContext.make()
    let model = model(context)
    model.start()
    var offered: [MadeOffer] = []
    model.onOffer = { offered.append($0) }
    let widget = try MadeSamples.widget(MadeSamples.water)
    let exchange = exchange
    let answer = try await Task.detached { try exchange.send(.init(widget: widget, place: "left")) }.value
    #expect(answer.problems.isEmpty && offered.map(\.place) == ["left"])
    // Nothing is in the catalog before the user's Add.
    #expect(context.widgets.descriptor("made.water") == nil && exchange.readListing().waiting == [widget])
    model.accept(try #require(offered.first), network: false, shortcuts: [])
    #expect(context.widgets.descriptor("made.water")?.sizes == [.wide] && exchange.readListing().added == [widget])

    let live = try #require(model.live["water"])
    live.press("more")
    live.press("more")
    await live.waitForPresses()
    #expect(live.state["glasses"]?.number == 2)
    await live.draw(.wide)
    #expect(live.drawings[.wide]?.presses == ["more"])

    let changed = try MadeSamples.widget(MadeSamples.water, ["name": "Water", "sizes": ["2x1", "2x2"]])
    model.accept(MadeOffer(widget: changed, place: nil), network: false, shortcuts: [])
    #expect(context.widgets.descriptor("made.water")?.nameKey == "Water" && model.added.count == 1)
    #expect(live.state["glasses"]?.number == 2)
    // Read again at the next start.
    let next = self.model(context)
    #expect(next.added == model.added)

    model.remove("water")
    #expect(context.widgets.descriptor("made.water") == nil && exchange.readListing().added.isEmpty)
    #expect(self.model(context).added.isEmpty)
  }

  @Test("a widget with problems is not offered, and Claude gets the list")
  func refused() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let model = model(try TestContext.make())
    model.start()
    let widget = try MadeSamples.widget("const widget = { draw() { return { nothing: 1 }; } };")
    let exchange = exchange
    let answer = try await Task.detached { try exchange.send(.init(widget: widget, place: nil)) }.value
    #expect(answer.problems.count == 1 && model.offers.isEmpty)
  }

  @Test("data is read only when allowed, and is forgotten when the permission goes")
  func network() async throws {
    let widget = try MadeSamples.widget(MadeSamples.weather, ["hosts": ["api.example.com"]])
    let asked = Counter()
    let live = MadeWidgetLive(
      AddedWidget(widget: widget), runner: EngineRunner(),
      load: { _, _ in
        await asked.add()
        return ["t": 21]
      })
    #expect(await !live.readData() && asked.isEmpty)
    live.update(AddedWidget(widget: widget, hosts: ["api.example.com"]))
    #expect(await live.readData())
    // Not again before its time.
    #expect(await !live.readData() && asked.count == 1)
    await live.draw(.wide)
    #expect(live.drawings[.wide] == .text("21°", .big, .primary, lines: 1))
    live.update(AddedWidget(widget: widget))
    await live.draw(.wide)
    #expect(live.drawings[.wide] == .text("–", .big, .primary, lines: 1))
  }

  @Test("a shortcut runs only when allowed")
  func shortcut() async throws {
    let widget = try MadeSamples.widget(
      "const widget = { press() { return { shortcut: 'Luci' }; }, draw() { return 'a'; } };", ["shortcuts": ["Luci"]])
    let ran = Counter()
    let live = MadeWidgetLive(
      AddedWidget(widget: widget), runner: EngineRunner(),
      runShortcut: { _ in
        await ran.add()
        return true
      })
    live.press("a")
    await live.waitForPresses()
    #expect(live.problem != nil && ran.isEmpty)
    // The drawing after the press leaves the warning where the user can read it.
    await live.draw(.wide)
    #expect(live.problem != nil)
    live.update(AddedWidget(widget: widget, shortcuts: ["Luci"]))
    #expect(live.problem == nil)
    live.press("a")
    await live.waitForPresses()
    for _ in 0..<500 where ran.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    #expect(ran.count == 1)
  }

  @Test("the connector speaks both revisions of the protocol")
  func protocolRevisions() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let server = MadeWidgetServer(exchange: exchange)
    func ask(_ message: JSONValue) throws -> JSONValue {
      let answer = try #require(server.answer(to: message.data))
      #expect(!answer.contains(0x0A))
      return try JSONValue(answer)
    }
    let old = try ask(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": "2025-06-18"]])
    #expect(old["result"]?["protocolVersion"]?.string == "2025-06-18" && old["id"]?.number == 1)
    #expect(server.answer(to: Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8)) == nil)
    let meta: (String) -> JSONValue = { ["_meta": ["io.modelcontextprotocol/protocolVersion": .string($0)]] }
    let new = try ask(["jsonrpc": "2.0", "id": "a", "method": "server/discover", "params": meta("2026-07-28")])
    #expect(new["result"]?["supportedVersions"]?.array == ["2026-07-28"])
    let unknown = try ask(["jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": meta("1900-01-01")])
    #expect(unknown["error"]?["code"]?.number == -32022)
    let tools = try ask(["jsonrpc": "2.0", "id": 3, "method": "tools/list"])
    #expect(tools["result"]?["tools"]?.array?.count == 3)
    let wrong = try ask([
      "jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": ["name": "make_widget", "arguments": ["id": "a"]],
    ])
    #expect(wrong["result"]?["isError"]?.bool == true)
    #expect(try ask(["jsonrpc": "2.0", "id": 5, "method": "nothing"])["error"]?["code"]?.number == -32601)
  }
}

@MainActor
private final class Counter {
  private(set) var count = 0
  var isEmpty: Bool { count < 1 }
  func add() { count += 1 }
}

@MainActor
private enum TestContext {
  static func make() throws -> ModuleContext {
    let defaults = try #require(UserDefaults(suiteName: "made-\(UUID().uuidString)"))
    return ModuleContext(
      moduleID: "islands", resources: ResourceBag(), events: EventBus(), surfaces: SurfaceManager(defaults: defaults),
      inputTaps: InputTapService(), settings: ModuleSettingsStore(defaults: defaults), hotkeys: Hotkeys(),
      sampler: SharedSampler())
  }
}
