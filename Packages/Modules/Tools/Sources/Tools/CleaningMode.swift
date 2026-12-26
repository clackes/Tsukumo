// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import Observation
import SwiftUI

/// Cleaning Mode, from the Vorssaint inventory: the keyboard is locked so it can be
/// wiped. Every key, modifier and media key is swallowed by the shared active tap
/// (Accessibility) and a dim veil on every screen counts down. It always ends by
/// itself after `duration`, and the mouse stays free for "Done": the keyboard can
/// never stay locked.
@MainActor
@Observable
final class CleaningMode {
  static let duration: TimeInterval = 60
  /// NX_SYSDEFINED: brightness, volume and media keys.
  static let systemDefined = CGEventType(rawValue: 14)

  private(set) var isOn = false
  /// The tap was refused: Accessibility is not allowed.
  private(set) var needsAccessibility = false
  @ObservationIgnored private let inputTaps: InputTapService
  @ObservationIgnored private let resources: ResourceBag
  @ObservationIgnored private var token: ResourceBag.Token?
  @ObservationIgnored private var windows: [NSPanel] = []
  @ObservationIgnored private var endTask: Task<Void, Never>?

  init(inputTaps: InputTapService, resources: ResourceBag) {
    self.inputTaps = inputTaps
    self.resources = resources
  }

  static var mask: CGEventMask {
    let types: [CGEventType?] = [.keyDown, .keyUp, .flagsChanged, systemDefined]
    return types.compactMap { $0 }.reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue }
  }

  /// Swallows every key before the other modules see it: the Switcher, the volume HUD
  /// and the quit protection subscribed earlier and would still answer.
  static func lock(_ inputTaps: InputTapService) throws(InputTapError) -> InputTapSubscription {
    try inputTaps.subscribe(.active, mask: mask, first: true) { _, _ in nil }
  }

  func start() {
    guard !isOn else { return }
    do {
      token = resources.addInputTap(try Self.lock(inputTaps))
    } catch {
      needsAccessibility = true
      return
    }
    needsAccessibility = false
    isOn = true
    let end = Date().addingTimeInterval(Self.duration)
    windows = NSScreen.screens.map { makeWindow(on: $0, until: end) }
    endTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(Self.duration))
      guard !Task.isCancelled else { return }
      self?.stop()
    }
  }

  func stop() {
    endTask?.cancel()
    endTask = nil
    if let token { resources.cancel(token) }
    token = nil
    for window in windows { window.close() }
    windows.removeAll()
    isOn = false
  }

  private func makeWindow(on screen: NSScreen, until end: Date) -> NSPanel {
    let panel = NSPanel(
      contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .screenSaver
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    panel.contentView = NSHostingView(rootView: CleaningView(end: end) { [weak self] in self?.stop() })
    panel.setFrame(screen.frame, display: false)
    panel.orderFrontRegardless()
    return panel
  }
}

private struct CleaningView: View {
  let end: Date
  let done: () -> Void

  var body: some View {
    ZStack {
      Color.black.opacity(0.78)
      VStack(spacing: 14) {
        Image(systemName: "keyboard.badge.ellipsis")
          .font(.system(size: 44, weight: .semibold))
          .foregroundStyle(.white.opacity(0.9))
        Text("The keyboard is locked for cleaning")
          .font(.system(size: 20, weight: .semibold))
        HStack(spacing: 4) {
          Text("It unlocks by itself in")
          Text(timerInterval: Date()...end, countsDown: true).monospacedDigit()
        }
        .font(.system(size: 13))
        .foregroundStyle(.white.opacity(0.7))
        Button("Done", action: done)
          .buttonStyle(.borderedProminent)
          .controlSize(.large)
          .padding(.top, 6)
      }
      .foregroundStyle(.white)
      .padding(32)
      .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
      .environment(\.colorScheme, .dark)
    }
    .ignoresSafeArea()
  }
}
