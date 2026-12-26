// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// What the registry hands to a module when it instantiates it.
@MainActor
public final class ModuleContext {
  public let moduleID: String
  /// All the module's resources go through here.
  public let resources: ResourceBag
  public let events: EventBus
  /// Status items and overlay windows, always tied to `resources`.
  public let surfaces: SurfaceManager
  /// Event taps shared between modules.
  public let inputTaps: InputTapService
  /// Persistent preferences isolated for the module.
  public let settings: ModuleSettingsStore
  /// Global hotkeys, with a single conflict table for the app.
  public let hotkeys: Hotkeys
  /// Sampling sources shared and suspended with the screen off/locked.
  public let sampler: SharedSampler
  /// Widgets shown in the islands (DESIGN.md §2.1.2): register them in `start()`.
  public let widgets: WidgetCatalog

  public init(
    moduleID: String,
    resources: ResourceBag,
    events: EventBus,
    surfaces: SurfaceManager,
    inputTaps: InputTapService,
    settings: ModuleSettingsStore,
    hotkeys: Hotkeys,
    sampler: SharedSampler,
    widgets: WidgetCatalog = WidgetCatalog()
  ) {
    self.moduleID = moduleID
    self.resources = resources
    self.events = events
    self.surfaces = surfaces
    self.inputTaps = inputTaps
    self.settings = settings
    self.hotkeys = hotkeys
    self.sampler = sampler
    self.widgets = widgets
  }
}

/// Contract of a Tsukumo module (DESIGN.md §4.2).
@MainActor
public protocol TsukumoModule: AnyObject, Sendable {
  /// Constant, readable without instantiating and off the MainActor.
  nonisolated static var descriptor: ModuleDescriptor { get }
  /// No side effects: no observers, timers, windows, items.
  init(context: ModuleContext)
  /// Registers resources only through `context.resources`.
  func start() async throws
  /// The `ResourceBag` cancels everything automatically after this call.
  func stop() async
  /// Built only when the Settings page is visible.
  var settings: AnyView { get }
  /// The module's tab in Tsukumo's menu bar panel, if it has one. Built only while
  /// the tab is shown: what it samples starts and stops with the view.
  var panel: AnyView? { get }
  /// Canary for private APIs.
  var health: ModuleHealth { get async }
  /// Puts back system settings the module keeps changed while Tsukumo is closed
  /// (a Dock preference, say, whose every write costs a Dock restart). Called when
  /// the user turns the module off and by "Uninstall", never on quit.
  static func restoreSystemState()
}

extension TsukumoModule {
  public var health: ModuleHealth {
    get async { .ok }
  }

  public var panel: AnyView? { nil }

  public static func restoreSystemState() {}
}
