// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import Foundation
import MadeWidgets
import ModuleKit
import Observation
import SwiftUI

/// A checked widget waiting for the user's Add.
struct MadeOffer: Codable, Equatable, Identifiable, Sendable {
  let widget: MadeWidget
  let place: String?
  var id: String { widget.id }
}

/// The widgets made by Claude (DESIGN.md §2.1.14): takes the connector's requests, checks
/// them, offers them, and keeps the ones the user adds in the shared catalog.
@MainActor
@Observable
final class MadeWidgetsModel {
  private(set) var added: [AddedWidget]
  private(set) var offers: [MadeOffer]
  private(set) var isChecking = false
  @ObservationIgnored private(set) var live: [String: MadeWidgetLive] = [:]
  @ObservationIgnored private var tokens: [String: ResourceBag.Token] = [:]
  @ObservationIgnored private var states: [String: JSONValue]
  @ObservationIgnored private var working: Task<Void, Never>?
  @ObservationIgnored private var source: DispatchSourceFileSystemObject?
  @ObservationIgnored let exchange: MadeWidgetExchange
  @ObservationIgnored let runner: any MadeScriptRunner
  @ObservationIgnored private let context: ModuleContext
  /// Shows a new offer; edits or removes from a widget's own menu.
  @ObservationIgnored var onOffer: ((MadeOffer) -> Void)?
  @ObservationIgnored var openSettings: () -> Void = {}
  @ObservationIgnored var menu: (String) -> [NSMenuItem] = { _ in [] }

  static let addedKey = "madeWidgets"
  static let offersKey = "madeOffers"
  static let statesKey = "madeStates"
  static let addedLimit = 40
  static let offersLimit = 10

  init(context: ModuleContext, exchange: MadeWidgetExchange, runner: any MadeScriptRunner) {
    self.context = context
    self.exchange = exchange
    self.runner = runner
    let settings = context.settings
    let id = context.moduleID
    // One by one: a widget this version cannot read does not take the others with it.
    let saved: [JSONValue] = settings.value(forKey: Self.addedKey, moduleID: id) ?? []
    added = saved.compactMap { try? JSONDecoder().decode(AddedWidget.self, from: $0.data) }
    offers = settings.value(forKey: Self.offersKey, moduleID: id) ?? []
    states = settings.value(forKey: Self.statesKey, moduleID: id) ?? [:]
  }

  static func catalogID(_ id: String) -> String { "made." + id }

  func start() {
    added.forEach(register)
    exchange.prepare()
    writeListing()
    watch()
    context.resources.addObserver(.NSCalendarDayChanged) { [weak self] in
      self?.live.values.forEach { $0.changed() }
    }
    context.resources.add(.other) { [weak self] in self?.stop() }
    takeRequests()
  }

  private func stop() {
    source?.cancel()
    source = nil
    working?.cancel()
    live = [:]
    tokens = [:]
  }

  /// The kernel says when the connector leaves a file: nothing runs in between.
  private func watch() {
    let descriptor = open(exchange.requests.path, O_EVTONLY)
    guard descriptor >= 0 else { return }
    let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
    source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.takeRequests() } }
    source.setCancelHandler { close(descriptor) }
    source.resume()
    self.source = source
  }

  func takeRequests() {
    let requests = exchange.takeRequests()
    guard !requests.isEmpty else { return }
    let before = working
    working = Task { [weak self] in
      await before?.value
      for (name, request) in requests where !Task.isCancelled { await self?.check(name, request) }
    }
  }

  func waitForRequests() async { await working?.value }

  private func check(_ name: String, _ request: MadeWidgetExchange.Request) async {
    isChecking = true
    defer { isChecking = false }
    let isKnown = offers.contains { $0.id == request.widget.id } || added.contains { $0.id == request.widget.id }
    guard isKnown || (offers.count < Self.offersLimit && added.count < Self.addedLimit) else {
      let problem = "The user has too many widgets, or too many waiting for an answer: ask them to add or remove some."
      return exchange.answer(name, .init(problems: [problem], picture: nil))
    }
    let outcome = await MadeWidgetCheck.run(request.widget, runner: runner)
    guard !Task.isCancelled else { return }
    if outcome.problems.isEmpty {
      let offer = MadeOffer(widget: request.widget, place: request.place)
      offers.removeAll { $0.id == offer.id }
      offers.append(offer)
      saveOffers()
      onOffer?(offer)
    }
    exchange.answer(name, .init(problems: outcome.problems, picture: outcome.picture))
  }

  // MARK: The user's choices

  /// Adds it, or puts it in place of the one with the same id, with what the user allowed.
  func accept(_ offer: MadeOffer, network: Bool, shortcuts: Set<String>) {
    let widget = offer.widget
    let item = AddedWidget(
      widget: widget, hosts: network ? Set(widget.hosts) : [], shortcuts: shortcuts.intersection(widget.shortcuts))
    if let index = added.firstIndex(where: { $0.id == item.id }) { added[index] = item } else { added.append(item) }
    offers.removeAll { $0.id == offer.id }
    saveOffers()
    saveAdded()
    live[item.id]?.update(item)
    register(item)
  }

  func discard(_ offer: MadeOffer) {
    offers.removeAll { $0.id == offer.id }
    saveOffers()
  }

  func allow(_ id: String, network: Bool? = nil, shortcut: String? = nil, isOn: Bool = true) {
    guard let index = added.firstIndex(where: { $0.id == id }) else { return }
    if let network { added[index].hosts = network ? Set(added[index].widget.hosts) : [] }
    if let shortcut {
      if isOn { added[index].shortcuts.insert(shortcut) } else { added[index].shortcuts.remove(shortcut) }
    }
    saveAdded()
    live[id]?.update(added[index])
  }

  func remove(_ id: String) {
    if let token = tokens.removeValue(forKey: id) { context.resources.cancel(token) }
    live[id] = nil
    states[id] = nil
    added.removeAll { $0.id == id }
    saveAdded()
    saveStates()
  }

  // MARK: The catalog

  private func register(_ item: AddedWidget) {
    let id = item.id
    let live = live[id] ?? MadeWidgetLive(item, state: states[id] ?? [:], runner: runner)
    live.onState = { [weak self] state in
      self?.states[id] = state
      self?.saveStates()
    }
    self.live[id] = live
    let sizes = item.widget.sizes.compactMap(WidgetSize.init(made:))
    guard !sizes.isEmpty else { return }
    let descriptor = WidgetDescriptor(
      id: Self.catalogID(id), nameKey: item.widget.name, symbol: item.widget.symbol, sizes: sizes,
      moduleID: context.moduleID)
    guard context.widgets.descriptor(descriptor.id) != descriptor else { return }
    let old = tokens[id]
    tokens[id] = context.widgets.register(descriptor, in: context.resources) { [weak self] size in
      MadeWidgetView(size: size, live: live, menu: { self?.menu(id) ?? [] }, openSettings: { self?.openSettings() })
    }
    // The new one first: the widget never leaves the catalog, nor the dock.
    if let old { context.resources.cancel(old) }
  }

  // MARK: Saving

  private func save(_ value: some Codable & Sendable, _ key: String) {
    try? context.settings.set(value, forKey: key, moduleID: context.moduleID)
  }

  private func saveAdded() {
    save(added, Self.addedKey)
    writeListing()
  }

  private func saveOffers() {
    save(offers, Self.offersKey)
    writeListing()
  }

  private func saveStates() { save(states, Self.statesKey) }

  private func writeListing() {
    exchange.write(.init(added: added.map(\.widget), waiting: offers.map(\.widget)))
  }
}
