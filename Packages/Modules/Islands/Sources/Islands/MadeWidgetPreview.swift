// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import MadeWidgets
import ModuleKit
import SwiftUI

/// Where an added widget goes.
enum MadePlace: Hashable {
  case right, left, library

  init(_ offer: MadeOffer, preferences: EdgePreferences) {
    self =
      switch offer.place {
      case "right": .right
      case "left": .left
      default: preferences.right ? .right : preferences.left ? .left : .library
      }
  }

  var side: EdgeSide? {
    switch self {
    case .right: .right
    case .left: .left
    case .library: nil
    }
  }
}

/// A widget from Claude before it is added: what it looks like, what it asks for, and the
/// user's Add. Closing the window keeps it for later, in Settings.
struct MadeWidgetPreview: View {
  let offer: MadeOffer
  /// The version in use, when this one replaces it.
  let current: AddedWidget?
  let runner: any MadeScriptRunner
  let onAdd: (_ network: Bool, _ shortcuts: Set<String>, _ place: MadePlace) -> Void
  let onDiscard: () -> Void
  @State private var size: WidgetSize
  @State private var node: MadeNode?
  @State private var allowsNetwork: Bool
  @State private var shortcuts: Set<String>
  @State private var place: MadePlace

  init(
    offer: MadeOffer, current: AddedWidget?, preferences: EdgePreferences, runner: any MadeScriptRunner,
    onAdd: @escaping (Bool, Set<String>, MadePlace) -> Void, onDiscard: @escaping () -> Void
  ) {
    self.offer = offer
    self.current = current
    self.runner = runner
    self.onAdd = onAdd
    self.onDiscard = onDiscard
    let hosts = Set(offer.widget.hosts)
    // Only what the user already allowed this widget stays allowed.
    _allowsNetwork = State(initialValue: !hosts.isEmpty && current?.hosts.isSuperset(of: hosts) == true)
    _shortcuts = State(initialValue: (current?.shortcuts ?? []).intersection(offer.widget.shortcuts))
    _place = State(initialValue: MadePlace(offer, preferences: preferences))
    _size = State(initialValue: Self.sizes(offer.widget).first ?? .wide)
  }

  private static func sizes(_ widget: MadeWidget) -> [WidgetSize] { widget.sizes.compactMap(WidgetSize.init(made:)) }

  var body: some View {
    let sizes = Self.sizes(offer.widget)
    let frame = WidgetMetrics.frame(size)
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 2) {
        Text(current == nil ? "A widget from Claude" : "Claude changed a widget").font(.headline)
        Text(verbatim: offer.widget.name).font(.subheadline).foregroundStyle(.secondary)
      }
      MadeTile(widget: offer.widget, node: node)
        .allowsHitTesting(false)
        .frame(width: frame.width, height: frame.height)
        .frame(maxWidth: .infinity, minHeight: 176)
        .background(Color(white: 0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
      if sizes.count > 1 {
        Picker("Size", selection: $size) {
          ForEach(sizes, id: \.self) { Text(verbatim: $0.description).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
      }
      permissions
      if current == nil {
        Picker("Put it on", selection: $place) {
          Text("Right island").tag(MadePlace.right)
          Text("Left island").tag(MadePlace.left)
          Text("Library only").tag(MadePlace.library)
        }
      }
      HStack {
        Button("Discard", action: onDiscard)
        Spacer()
        Button(current == nil ? "Add" : "Update") { onAdd(allowsNetwork, shortcuts, place) }
          .buttonStyle(.borderedProminent)
      }
    }
    .padding(20)
    .frame(width: 360)
    .task(id: size) {
      node = try? await MadeScript(widget: offer.widget, runner: runner).draw(size, state: [:], isPreview: true)
    }
  }

  @ViewBuilder private var permissions: some View {
    VStack(alignment: .leading, spacing: 8) {
      if offer.widget.hosts.isEmpty, offer.widget.shortcuts.isEmpty {
        Label("It reads no outside data and runs no shortcuts", systemImage: "lock.fill")
          .font(.callout).foregroundStyle(.secondary)
      }
      MadePermissionRows(
        widget: offer.widget, allowsNetwork: $allowsNetwork,
        allowsShortcut: { name in
          Binding(
            get: { shortcuts.contains(name) },
            set: { if $0 { shortcuts.insert(name) } else { shortcuts.remove(name) } })
        })
      if !offer.widget.hosts.isEmpty {
        Text("The preview shows example data.").font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}

/// What a widget asks for, off until the user turns it on. In the preview and Settings.
struct MadePermissionRows: View {
  let widget: MadeWidget
  @Binding var allowsNetwork: Bool
  let allowsShortcut: (String) -> Binding<Bool>

  var body: some View {
    if !widget.hosts.isEmpty {
      Toggle(isOn: $allowsNetwork) {
        Text("Read data from the internet")
        Text(verbatim: "Only " + widget.hosts.formatted(.list(type: .and))).font(.caption)
      }
    }
    ForEach(widget.shortcuts, id: \.self) { name in
      Toggle(isOn: allowsShortcut(name)) {
        Text("Run a shortcut")
        Text(verbatim: name).font(.caption)
      }
    }
  }
}

/// The window of the preview: above the others, without taking the keyboard.
@MainActor
final class MadePreviewWindow: NSObject, NSWindowDelegate {
  private var panel: NSPanel?
  private(set) var offerID: String?
  var onClose: (() -> Void)?

  func show(_ view: MadeWidgetPreview) {
    close()
    offerID = view.offer.id
    let panel = NSPanel(
      contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
      backing: .buffered, defer: true)
    panel.title = String(localized: "A widget from Claude")
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
    panel.standardWindowButton(.zoomButton)?.isHidden = true
    panel.isFloatingPanel = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.becomesKeyOnlyIfNeeded = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.delegate = self
    let host = NSHostingController(rootView: view)
    host.sizingOptions = .preferredContentSize
    panel.contentViewController = host
    panel.setContentSize(host.view.fittingSize)
    panel.center()
    panel.orderFrontRegardless()
    self.panel = panel
  }

  func close() {
    panel?.delegate = nil
    panel?.close()
    panel = nil
    offerID = nil
  }

  func windowWillClose(_ notification: Notification) {
    panel = nil
    offerID = nil
    onClose?()
  }
}
