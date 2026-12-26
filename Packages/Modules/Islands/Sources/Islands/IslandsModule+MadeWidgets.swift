// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import Foundation
import MadeWidgets
import ModuleKit

/// Widgets made by Claude (DESIGN.md §2.1.14): their preview, their place, their menu.
extension IslandsModule {
  static let connectorName = "WidgetConnector"

  func registerMadeWidgets() {
    // Its helpers are in the app: in a test there is nothing to run them, nor a folder to watch.
    guard Bundle.main.url(forAuxiliaryExecutable: Self.connectorName) != nil else { return }
    let made = MadeWidgetsModel(
      context: context, exchange: MadeWidgetExchange(folder: MadeWidgetExchange.standardFolder),
      runner: MadeScriptHelper())
    self.made = made
    made.onOffer = { [weak self] in self?.previewMade($0) }
    made.openSettings = { [events = context.events, id = context.moduleID] in events.requestSettings(of: id) }
    made.menu = { [weak self] id in self?.madeMenu(id) ?? [] }
    context.widgets.create = { [weak self] in self?.createWithClaude() }
    context.resources.add(.window) { [weak self, widgets = context.widgets] in
      widgets.create = nil
      self?.madePreview.close()
      self?.made = nil
    }
    made.start()
  }

  /// Shows an offer; one that comes while another is on screen waits for its turn.
  func previewMade(_ offer: MadeOffer) {
    guard let made, madePreview.offerID == nil || madePreview.offerID == offer.id else { return }
    madePreview.onClose = nil
    madePreview.show(
      MadeWidgetPreview(
        offer: offer, current: made.added.first { $0.id == offer.id }, preferences: preferences, runner: made.runner,
        onAdd: { [weak self] network, shortcuts, place in
          self?.addMade(offer, network: network, shortcuts: shortcuts, place: place)
        },
        onDiscard: { [weak self] in
          self?.made?.discard(offer)
          self?.madePreview.close()
          self?.previewNextMade()
        }))
  }

  private func previewNextMade() {
    if let next = made?.offers.first { previewMade(next) }
  }

  private func addMade(_ offer: MadeOffer, network: Bool, shortcuts: Set<String>, place: MadePlace) {
    guard let made else { return }
    let isNew = !made.added.contains { $0.id == offer.id }
    made.accept(offer, network: network, shortcuts: shortcuts)
    madePreview.close()
    if isNew, let side = place.side { placeMade(offer.id, on: side) }
    previewNextMade()
  }

  /// On the page in view, or on a new one, and shown at once.
  func placeMade(_ id: String, on side: EdgeSide) {
    guard let descriptor = context.widgets.descriptor(MadeWidgetsModel.catalogID(id)) else { return }
    if controllers[side] == nil { setEdge(side, on: true) }
    guard let controller = controllers[side] else { return }
    let board = controller.model.board
    let wasEditing = board.isEditing
    if !board.isPlaced(descriptor.id) { board.add(descriptor) }
    if !wasEditing { board.isEditing = false }
    controller.showForAMoment()
  }

  /// Out of Tsukumo and of the islands' pages.
  func removeMade(_ id: String) {
    let widgetID = MadeWidgetsModel.catalogID(id)
    for controller in controllers.values {
      let board = controller.model.board
      let placed = board.grid.pages.flatMap(\.self).filter { $0.widgetID == widgetID }
      placed.forEach(board.remove)
    }
    made?.remove(id)
  }

  private func madeMenu(_ id: String) -> [NSMenuItem] {
    guard let widget = made?.added.first(where: { $0.id == id })?.widget else { return [] }
    return [
      ActionMenuItem(String(localized: "Change with Claude…")) { [weak self] in self?.changeWithClaude(widget) },
      ActionMenuItem(String(localized: "Settings…")) { [weak self] in
        guard let self else { return }
        context.events.requestSettings(of: context.moduleID)
      },
      .separator(),
      ActionMenuItem(String(localized: "Delete “\(widget.name)”")) { [weak self] in self?.confirmRemoval(widget) },
    ]
  }

  func confirmRemoval(_ widget: MadeWidget) {
    let alert = NSAlert()
    alert.messageText = String(localized: "Delete “\(widget.name)”?")
    alert.informativeText = String(localized: "The widget and what it remembers are deleted.")
    alert.addButton(withTitle: String(localized: "Delete")).hasDestructiveAction = true
    alert.addButton(withTitle: String(localized: "Cancel"))
    let previous = NSWorkspace.shared.frontmostApplication
    NSApp.activate()
    if alert.runModal() == .alertFirstButtonReturn { removeMade(widget.id) }
    // Back to the app in use.
    if previous != .current { previous?.activate() }
  }

  // MARK: Claude

  /// A new chat with the request begun; the first time, the settings that connect Claude.
  func createWithClaude() {
    guard made?.exchange.hasBeenUsed == true, ClaudeChat.isInstalled else {
      context.events.requestSettings(of: context.moduleID)
      return
    }
    openClaude(String(localized: "Make me a Tsukumo widget that "))
  }

  func changeWithClaude(_ widget: MadeWidget) {
    openClaude(String(localized: "Change my Tsukumo widget “\(widget.name)” (id: \(widget.id)) like this: "))
  }

  private func openClaude(_ text: String) {
    guard let link = ClaudeChat.link(text) else { return }
    NSWorkspace.shared.open(link)
  }

  /// The extension the Claude app installs, after asking the user.
  static var claudeExtension: URL? { Bundle.main.url(forResource: "Tsukumo", withExtension: "mcpb") }

  /// What the user runs once for Claude Code.
  static var claudeCodeCommand: String? {
    guard let connector = Bundle.main.url(forAuxiliaryExecutable: connectorName) else { return nil }
    let path = connector.path.replacingOccurrences(of: "'", with: "'\\''")
    return "claude mcp add --transport stdio --scope user tsukumo -- '\(path)'"
  }
}
