// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import SwiftUI

/// Clipboard history (DESIGN.md §2.1.4): the latest copies in a widget for the islands
/// and the Dock strip. macOS posts no "pasteboard changed" notification, so the
/// pasteboard's change counter (one integer, no alert) is read every second with 30%
/// tolerance, only while the screen is awake and the session active, and at every app
/// switch. Contents are read only when the counter moves and macOS allows it. From
/// Vorssaint's inventory: copied links can lose their trackers, and the clipboard can
/// be cleared after a delay (one one-shot timer per copy) or when the screen locks.
/// From NotchNook's: the history's size, how long copies stay and apps whose copies
/// are never kept.
@MainActor
public final class ClipboardModule: TsukumoModule {
  public nonisolated static let descriptor = ModuleDescriptor(
    id: "clipboard",
    nameKey: "Clipboard",
    summaryKey: "A history of what you copied.",
    guideKey: "What you copy is kept in the Clipboard tab of Tsukumo's menu. Click an item to copy it again.",
    group: .typing,
    symbol: "doc.on.clipboard",
    tint: .teal,
    energyClass: .low
  )

  static let interval: Duration = .seconds(1)

  private let context: ModuleContext
  private(set) var history: ClipboardHistory?
  private(set) var options: ClipboardOptions?
  private let pasteboard = NSPasteboard.general
  private var lastChange = 0
  private var polling: ResourceBag.Token?
  private var screenAwake = true
  private var sessionActive = true
  private var clearTask: Task<Void, Never>?
  private var plainPasteToken: ResourceBag.Token?
  private var registeredPlainPaste: Hotkey?

  public init(context: ModuleContext) {
    self.context = context
  }

  public func start() async throws {
    let history = ClipboardHistory()
    self.history = history
    history.access = ClipboardAccess(pasteboard.accessBehavior)
    options = loadOptions()
    applyHistoryOptions()
    // What is on the clipboard now is the first entry, if macOS lets us read it.
    lastChange = -1
    check()
    context.widgets.register(
      WidgetDescriptor(
        id: "clipboard.history", nameKey: "Clipboard", symbol: Self.descriptor.symbol, sizes: [.large, .wide],
        moduleID: context.moduleID),
      in: context.resources
    ) { [weak self] size in
      ClipboardWidget(
        size: size, history: history, copy: { self?.copy($0) }, requestAccess: { self?.requestAccess() })
    }
    observeSystem()
    updatePolling()
    registerPlainPaste()
  }

  public func stop() async {
    polling = nil
    clearTask?.cancel()
    clearTask = nil
    plainPasteToken = nil
    registeredPlainPaste = nil
    options = nil
    history?.clear()
    history = nil
  }

  public var settings: AnyView {
    AnyView(ClipboardSettingsView(module: self))
  }

  public var panel: AnyView? {
    guard let history, let options else { return nil }
    return AnyView(ClipboardPanelView(module: self, history: history, options: options))
  }

  private func loadOptions() -> ClipboardOptions {
    let id = Self.descriptor.id
    let settings = context.settings
    let options = ClipboardOptions()
    options.cleansLinks = settings.value(forKey: "cleansLinks", moduleID: id) ?? false
    options.clearDelay = settings.value(forKey: "clearDelay", moduleID: id) ?? .never
    options.clearsOnLock = settings.value(forKey: "clearsOnLock", moduleID: id) ?? false
    options.plainPasteHotkey = settings.value(forKey: "plainPasteHotkey", moduleID: id)
    options.historySize = settings.value(forKey: "historySize", moduleID: id) ?? .thirty
    options.retention = settings.value(forKey: "retention", moduleID: id) ?? .untilQuit
    options.ignoredApps = settings.value(forKey: "ignoredApps", moduleID: id) ?? []
    options.closesAfterCopy = settings.value(forKey: "closesAfterCopy", moduleID: id) ?? false
    options.searchesOnOpen = settings.value(forKey: "searchesOnOpen", moduleID: id) ?? false
    options.onChange = { [weak self, weak options] in
      guard let options else { return }
      try? settings.set(options.historySize, forKey: "historySize", moduleID: id)
      try? settings.set(options.retention, forKey: "retention", moduleID: id)
      try? settings.set(options.ignoredApps, forKey: "ignoredApps", moduleID: id)
      try? settings.set(options.closesAfterCopy, forKey: "closesAfterCopy", moduleID: id)
      try? settings.set(options.searchesOnOpen, forKey: "searchesOnOpen", moduleID: id)
      self?.applyHistoryOptions()
      try? settings.set(options.cleansLinks, forKey: "cleansLinks", moduleID: id)
      try? settings.set(options.clearDelay, forKey: "clearDelay", moduleID: id)
      try? settings.set(options.clearsOnLock, forKey: "clearsOnLock", moduleID: id)
      try? settings.set(options.plainPasteHotkey, forKey: "plainPasteHotkey", moduleID: id)
      self?.scheduleClear()
      if options.plainPasteHotkey != self?.registeredPlainPaste { self?.registerPlainPaste() }
    }
    return options
  }

  /// The chosen size and age, applied to what is already in the history.
  private func applyHistoryOptions() {
    guard let history, let options else { return }
    history.limit = options.historySize.rawValue
    if let cutoff = options.retention.cutoff() { history.removeCopies(before: cutoff) }
  }

  private func observeSystem() {
    let workspace = NSWorkspace.shared.notificationCenter
    let resources = context.resources
    resources.addObserver(NSWorkspace.didActivateApplicationNotification, center: workspace) { [weak self] in
      self?.check()
    }
    resources.addObserver(Self.screenLocked, center: DistributedNotificationCenter.default()) { [weak self] in
      guard let self, options?.clearsOnLock == true else { return }
      clearPasteboard()
    }
    // Back from System Settings: the permission may have changed.
    resources.addObserver(NSApplication.didBecomeActiveNotification) { [weak self] in self?.refreshAccess() }
    let states: [(Notification.Name, @MainActor (ClipboardModule) -> Void)] = [
      (NSWorkspace.screensDidSleepNotification, { $0.screenAwake = false }),
      (NSWorkspace.screensDidWakeNotification, { $0.screenAwake = true }),
      (NSWorkspace.sessionDidResignActiveNotification, { $0.sessionActive = false }),
      (NSWorkspace.sessionDidBecomeActiveNotification, { $0.sessionActive = true }),
    ]
    for (name, change) in states {
      resources.addObserver(name, center: workspace) { [weak self] in
        guard let self else { return }
        change(self)
        updatePolling()
      }
    }
  }

  private func updatePolling() {
    let shouldPoll = screenAwake && sessionActive
    if shouldPoll, polling == nil {
      polling = context.resources.addTimer(every: Self.interval, tolerance: .milliseconds(300)) { [weak self] in
        self?.check()
      }
      check()
    } else if !shouldPoll, let polling {
      context.resources.cancel(polling)
      self.polling = nil
    }
  }

  /// Reads the copy only if the counter moved and macOS lets Tsukumo read without an alert.
  func check() {
    if let cutoff = options?.retention.cutoff() { history?.removeCopies(before: cutoff) }
    let count = pasteboard.changeCount
    guard count != lastChange, let history else { return }
    lastChange = count
    scheduleClear()
    history.access = ClipboardAccess(pasteboard.accessBehavior)
    guard history.access == .allowed else { return }
    let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    let ignored = Set(options?.ignoredApps ?? [])
    guard var content = ClipboardReader.read(pasteboard, frontmostApp: app, ignoredApps: ignored) else { return }
    if options?.cleansLinks == true, case .link(let url) = content, let clean = rewriteClean(url) {
      content = .link(clean)
    }
    history.add(content, from: app)
  }

  /// Puts the link back without its trackers, if the copy is only that link.
  private func rewriteClean(_ url: URL) -> URL? {
    let types = (pasteboard.types ?? []).map(\.rawValue)
    guard URLCleaner.canRewrite(types: types), let result = URLCleaner.clean(url.absoluteString),
      !result.removed.isEmpty, let clean = URL(string: result.url)
    else { return nil }
    ClipboardReader.write(.link(clean), to: pasteboard)
    lastChange = pasteboard.changeCount
    return clean
  }

  /// Copies a link without its trackers; it replaces the original in the list.
  /// Answers the new entry's id.
  func copyClean(_ entry: ClipboardEntry) -> UUID? {
    guard case .link(let url) = entry.content, let result = URLCleaner.clean(url.absoluteString),
      !result.removed.isEmpty, let clean = URL(string: result.url), let history
    else { return nil }
    history.remove(entry.id)
    copy(ClipboardEntry(content: .link(clean)))
    return history.entries.first?.id
  }

  /// One one-shot timer for the copy on the clipboard now; a newer copy replaces it.
  private func scheduleClear() {
    clearTask?.cancel()
    clearTask = nil
    guard let delay = options?.clearDelay.duration else { return }
    let count = pasteboard.changeCount
    clearTask = Task { [weak self] in
      try? await Task.sleep(for: delay, tolerance: .seconds(1))
      guard !Task.isCancelled, let self, pasteboard.changeCount == count else { return }
      clearPasteboard()
    }
  }

  /// Empties the clipboard; the history in Tsukumo stays.
  func clearPasteboard() {
    clearTask?.cancel()
    clearTask = nil
    pasteboard.clearContents()
    lastChange = pasteboard.changeCount
  }

  private func refreshAccess() {
    guard let history else { return }
    let wasAllowed = history.access == .allowed
    history.access = ClipboardAccess(pasteboard.accessBehavior)
    // Just allowed: what is on the clipboard now is read right away.
    if history.access == .allowed, !wasAllowed { lastChange = -1 }
    check()
  }

  /// The "Paste as plain text" shortcut, while Clipboard is on.
  private func registerPlainPaste() {
    if let plainPasteToken { context.resources.cancel(plainPasteToken) }
    plainPasteToken = nil
    options?.hotkeyProblem = nil
    registeredPlainPaste = options?.plainPasteHotkey
    guard let hotkey = registeredPlainPaste else { return }
    do {
      let subscription = try context.hotkeys.register(hotkey) { [weak self] in self?.pastePlain() }
      plainPasteToken = context.resources.addHotkey(subscription)
    } catch HotkeyError.unsupportedCombination {
      options?.hotkeyProblem = String(localized: "The shortcut needs ⌘ or ⌃.")
    } catch {
      options?.hotkeyProblem = String(localized: "Shortcut already in use.")
    }
  }

  private func pastePlain() {
    guard history?.access == .allowed else {
      requestAccess()
      return
    }
    Task {
      let pasted = await PlainPaste.paste(from: pasteboard) { [weak self] in self?.lastChange = $0 }
      if !pasted { NSSound.beep() }
    }
  }

  /// Puts an entry back on the clipboard and at the top of the list.
  func copy(_ entry: ClipboardEntry) {
    ClipboardReader.write(entry.content, to: pasteboard)
    lastChange = pasteboard.changeCount
    history?.add(entry.content)
    scheduleClear()
  }

  /// From a click: one read makes macOS ask and list Tsukumo under Paste from Other
  /// Apps, where "Allow" makes the next reads silent.
  func requestAccess() {
    if history?.access == .needsPermission {
      _ = pasteboard.string(forType: .string)
      refreshAccess()
    }
    guard history?.access != .allowed else { return }
    NSWorkspace.shared.open(Self.privacySettings)
  }

  static let screenLocked = Notification.Name("com.apple.screenIsLocked")

  static let privacySettings =
    URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard")
    ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")
}
