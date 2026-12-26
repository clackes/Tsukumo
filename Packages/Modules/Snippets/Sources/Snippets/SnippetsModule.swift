// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// Text snippets (DESIGN.md §2.8, from the Vorssaint inventory): typing a trigger such
/// as `;mail` replaces it with its text, and the panel tab copies any snippet with a
/// click. The keyboard tap (active, Accessibility) exists only while expansion is on
/// and there is at least one snippet; it keeps the last few characters in memory, as
/// many as the longest trigger, and forgets them at every click, caret move or app
/// switch.
@MainActor
public final class SnippetsModule: TsukumoModule {
  public nonisolated static let descriptor = ModuleDescriptor(
    id: "snippets",
    nameKey: "Snippets",
    summaryKey: "Short triggers that type longer text.",
    guideKey: "Type a short trigger in any app and it becomes the longer text.",
    group: .typing,
    symbol: "text.insert",
    tint: .indigo,
    permissions: [.accessibility],
    energyClass: .low
  )

  private let context: ModuleContext
  private let core = SnippetCore()
  private var store: SnippetStore?
  private var tapTokens: [ResourceBag.Token] = []

  public init(context: ModuleContext) {
    self.context = context
  }

  public func start() async throws {
    let id = Self.descriptor.id
    let settings = context.settings
    let store = SnippetStore()
    store.snippets =
      settings.value(forKey: "snippets", moduleID: id)
      ?? [Snippet(trigger: ";date", text: "{{date}}")]
    store.expandsWhileTyping = settings.value(forKey: "expandsWhileTyping", moduleID: id) ?? true
    store.onChange = { [weak self, weak store] in
      guard let self, let store else { return }
      try? settings.set(store.snippets, forKey: "snippets", moduleID: id)
      try? settings.set(store.expandsWhileTyping, forKey: "expandsWhileTyping", moduleID: id)
      apply(store)
    }
    self.store = store
    apply(store)
  }

  public func stop() async {
    tapTokens.removeAll()
    store = nil
  }

  public var settings: AnyView { AnyView(SnippetsSettingsView(store: store)) }

  public var panel: AnyView? {
    guard let store else { return nil }
    return AnyView(SnippetsPanelView(store: store))
  }

  /// The tap lives only while it has something to do.
  private func apply(_ store: SnippetStore) {
    core.setSnippets(store.snippets)
    let wanted = store.expandsWhileTyping && store.snippets.contains { Snippet.isValidTrigger($0.trigger) }
    if wanted, tapTokens.isEmpty {
      startTap(store)
    } else if !wanted, !tapTokens.isEmpty {
      for token in tapTokens { context.resources.cancel(token) }
      tapTokens.removeAll()
      store.needsAccessibility = false
    }
  }

  private func startTap(_ store: SnippetStore) {
    let core = self.core
    let handler: InputTapHandler = { [weak self] type, event in
      if let id = core.handle(type, event) {
        Task { @MainActor in self?.expand(id) }
      }
      return event
    }
    let mask = [CGEventType.keyDown, .leftMouseDown, .rightMouseDown].reduce(CGEventMask(0)) {
      $0 | CGEventMask(1) << $1.rawValue
    }
    do {
      let subscription = try context.inputTaps.subscribe(.active, mask: mask, handler: handler)
      tapTokens.append(context.resources.addInputTap(subscription))
    } catch {
      store.needsAccessibility = true
      return
    }
    store.needsAccessibility = false
    let refresh: @MainActor () -> Void = { [weak self] in self?.frontmostChanged() }
    let workspace = NSWorkspace.shared.notificationCenter
    let activation = NSWorkspace.didActivateApplicationNotification
    tapTokens.append(context.resources.addObserver(activation, center: workspace, handler: refresh))
    frontmostChanged()
  }

  private func frontmostChanged() {
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    core.frontmostChanged(isTsukumo: front == ProcessInfo.processInfo.processIdentifier)
  }

  private func expand(_ id: UUID) {
    guard let snippet = store?.snippets.first(where: { $0.id == id }) else { return }
    let text = Snippet.expand(snippet.text)
    let length = snippet.trigger.count
    Task { await SnippetTyper.replace(triggerLength: length, with: text) }
  }
}

/// The snippets and the expansion switch, shared by Settings and the panel tab.
@MainActor
@Observable
final class SnippetStore {
  var snippets: [Snippet] = [] {
    didSet { if snippets != oldValue { onChange?() } }
  }
  var expandsWhileTyping = true {
    didSet { if expandsWhileTyping != oldValue { onChange?() } }
  }
  /// The keyboard tap was refused: Accessibility is not allowed.
  var needsAccessibility = false
  @ObservationIgnored var onChange: (() -> Void)?

  /// Why a snippet's trigger will not fire, if it will not.
  func problem(with snippet: Snippet) -> LocalizedStringKey? {
    if !Snippet.isValidTrigger(snippet.trigger) { return "Two characters or more, without spaces." }
    if snippets.first(where: { $0.trigger == snippet.trigger })?.id != snippet.id {
      return "Another snippet already uses this trigger."
    }
    return nil
  }
}
