// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit
import SwiftUI

/// A shake of the pointer from side to side: three turns, each after at least
/// `minTravel` points the other way, within `window` seconds. Pure, so it is tested.
struct PointerShake {
  static let window: TimeInterval = 0.8
  static let turnsNeeded = 3

  /// 0 (a wide shake is needed) to 2 (a small one is enough), NotchNook's range.
  var sensitivity = 1.0
  private var extreme: Double?
  private var direction = 0
  private var turns: [TimeInterval] = []

  init(sensitivity: Double = 1) {
    self.sensitivity = min(max(sensitivity, 0), 2)
  }

  /// 60 points at 0, 40 at 1, 20 at 2.
  var minTravel: Double { 60 - 20 * sensitivity }

  /// The pointer's position along the screen at `time`; true once it has shaken.
  mutating func feed(along position: Double, at time: TimeInterval) -> Bool {
    guard let edge = extreme else {
      extreme = position
      return false
    }
    switch direction {
    case 0:
      if abs(position - edge) >= minTravel {
        direction = position > edge ? 1 : -1
        extreme = position
      }
    case 1:
      if position > edge {
        extreme = position
      } else if edge - position >= minTravel {
        turn(to: -1, at: position, time: time)
      }
    default:
      if position < edge {
        extreme = position
      } else if position - edge >= minTravel {
        turn(to: 1, at: position, time: time)
      }
    }
    turns.removeAll { time - $0 > Self.window }
    guard turns.count >= Self.turnsNeeded else { return false }
    self = PointerShake(sensitivity: sensitivity)
    return true
  }

  private mutating func turn(to newDirection: Int, at position: Double, time: TimeInterval) {
    turns.append(time)
    direction = newDirection
    extreme = position
  }
}

/// The files in the Pocket, in memory: they are references, nothing is moved.
@Observable
@MainActor
final class PocketModel {
  static let limit = 8
  var items: [ShelfItem] = []

  func add(_ urls: [URL]) { items = Shelf.adding(urls, to: items, limit: Self.limit) }
  func remove(_ id: UUID) { items.removeAll { $0.id == id } }
}

/// Watches the drags that start anywhere for a shake while files are carried: only a
/// click monitor at rest; the drag monitor lives from the press to the release, and the
/// drag pasteboard is read only once the pointer has shaken (as `FileDragMonitor`).
@MainActor
final class PocketShakeMonitor {
  private let resources: ResourceBag
  private let sensitivity: Double
  private let onShake: (CGPoint) -> Void
  private let onDragEnd: () -> Void
  private var downToken: ResourceBag.Token?
  private var dragToken: ResourceBag.Token?
  private var shake = PointerShake()
  private var baseline = 0
  private var fired = false

  init(
    resources: ResourceBag, sensitivity: Double, onShake: @escaping (CGPoint) -> Void,
    onDragEnd: @escaping () -> Void
  ) {
    self.resources = resources
    self.sensitivity = sensitivity
    self.onShake = onShake
    self.onDragEnd = onDragEnd
    downToken = try? resources.addGlobalMonitor(matching: .leftMouseDown) { [weak self] _ in self?.begin() }
  }

  func invalidate() {
    end(notify: false)
    if let downToken { resources.cancel(downToken) }
    downToken = nil
  }

  private func begin() {
    end(notify: false)
    baseline = NSPasteboard(name: .drag).changeCount
    shake = PointerShake(sensitivity: sensitivity)
    dragToken = try? resources.addGlobalMonitor(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
      if event.type == .leftMouseUp {
        self?.end(notify: true)
      } else {
        self?.dragged(at: event.timestamp)
      }
    }
  }

  private func dragged(at time: TimeInterval) {
    let point = NSEvent.mouseLocation
    guard !fired, shake.feed(along: point.x, at: time) else { return }
    let pasteboard = NSPasteboard(name: .drag)
    guard pasteboard.changeCount != baseline, pasteboard.availableType(from: [.fileURL]) != nil else { return }
    fired = true
    onShake(point)
  }

  private func end(notify: Bool) {
    if let dragToken { resources.cancel(dragToken) }
    dragToken = nil
    let didFire = fired
    fired = false
    if notify, didFire { onDragEnd() }
  }
}

/// NotchNook's Pocket: shaking the pointer while dragging files opens a small floating
/// shelf under it; files dropped there stay until dragged out elsewhere or the Pocket
/// is closed. Left empty when the drag ends, it goes by itself.
@MainActor
final class PocketController {
  static let size = CGSize(width: 236, height: 176)
  let model = PocketModel()
  private var panel: NSPanel?
  private var monitor: PocketShakeMonitor?
  private var closing: Task<Void, Never>?

  init(resources: ResourceBag, sensitivity: Double) {
    monitor = PocketShakeMonitor(
      resources: resources, sensitivity: sensitivity,
      onShake: { [weak self] point in self?.show(at: point) },
      onDragEnd: { [weak self] in self?.dragEnded() })
  }

  func invalidate() {
    monitor?.invalidate()
    monitor = nil
    close()
  }

  /// Centred on the pointer, so the drag is already over it, inside the screen's
  /// visible part.
  static func frame(around point: CGPoint, in visible: CGRect) -> CGRect {
    let left = min(max(point.x - size.width / 2, visible.minX), visible.maxX - size.width)
    let bottom = min(max(point.y - size.height / 2, visible.minY), visible.maxY - size.height)
    return CGRect(origin: CGPoint(x: left, y: bottom), size: size)
  }

  private func show(at point: CGPoint) {
    closing?.cancel()
    let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
    let frame = Self.frame(around: point, in: screen?.visibleFrame ?? CGRect(origin: .zero, size: Self.size))
    if let panel {
      panel.setFrame(frame, display: true)
    } else {
      panel = makePanel(frame: frame)
    }
    panel?.orderFrontRegardless()
  }

  private func makePanel(frame: CGRect) -> NSPanel {
    let panel = NSPanel(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isFloatingPanel = true
    panel.level = .floating
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = true
    panel.isMovableByWindowBackground = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.isReleasedWhenClosed = false
    panel.contentView = NSHostingView(rootView: PocketView(model: model) { [weak self] in self?.close() })
    return panel
  }

  /// The drop, if there is one, arrives about when the drag ends: an empty Pocket waits
  /// a moment before it goes.
  private func dragEnded() {
    guard model.items.isEmpty else { return }
    closing?.cancel()
    closing = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(600))
      guard !Task.isCancelled, let self, self.model.items.isEmpty else { return }
      self.close()
    }
  }

  func close() {
    closing?.cancel()
    closing = nil
    panel?.orderOut(nil)
    panel = nil
    model.items = []
  }
}

/// The Pocket: its content, and where files are dropped.
struct PocketView: View {
  let model: PocketModel
  let onClose: () -> Void
  @State private var isTargeted = false

  var body: some View {
    PocketContent(model: model, isTargeted: isTargeted, onClose: onClose)
      .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
        for provider in providers {
          _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
            guard let url = (object as? NSURL) as URL? else { return }
            Task { @MainActor in model.add([url]) }
          }
        }
        return !providers.isEmpty
      }
  }
}

/// The Pocket's files, or where to drop them; apart from the drop, so it renders
/// offscreen.
struct PocketContent: View {
  let model: PocketModel
  let isTargeted: Bool
  let onClose: () -> Void

  var body: some View {
    VStack(spacing: 6) {
      HStack {
        Text("Pocket").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
        Spacer()
        Button(action: onClose) {
          Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(.white.opacity(0.7), .clear)
        }
        .buttonStyle(.plain)
        .help(Text("Close"))
        .accessibilityLabel(Text("Close"))
      }
      if model.items.isEmpty {
        VStack(spacing: 6) {
          Image(systemName: "tray.and.arrow.down").font(.system(size: 26, weight: .medium))
          Text("Drop files here").font(.system(size: 11))
        }
        .foregroundStyle(.white.opacity(isTargeted ? 0.95 : 0.6))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(50), spacing: 4), count: 4), spacing: 6) {
          ForEach(model.items) { item in PocketItemView(item: item) { model.remove(item.id) } }
        }
        Spacer(minLength: 0)
      }
    }
    .padding(10)
    .frame(width: PocketController.size.width, height: PocketController.size.height)
    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.black.opacity(0.9)))
    .overlay(
      RoundedRectangle(cornerRadius: 18, style: .continuous)
        .strokeBorder(.white.opacity(isTargeted ? 0.55 : 0.12), lineWidth: isTargeted ? 2 : 1)
    )
    .environment(\.colorScheme, .dark)
  }
}

/// One file in the Pocket: dragged out to use it, double-clicked to open it.
private struct PocketItemView: View {
  let item: ShelfItem
  let onRemove: () -> Void

  var body: some View {
    VStack(spacing: 2) {
      Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
        .resizable()
        .frame(width: 34, height: 34)
      Text(verbatim: item.url.lastPathComponent)
        .font(.system(size: 9))
        .lineLimit(1)
        .truncationMode(.middle)
        .frame(width: 50)
    }
    .foregroundStyle(.white)
    .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
    .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
    .contextMenu {
      Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
      Button("Remove", action: onRemove)
    }
    .accessibilityElement(children: .combine)
  }
}

extension IslandModule {
  func setPocketEnabled(_ value: Bool) {
    guard let model, model.pocketEnabled != value else { return }
    model.pocketEnabled = value
    try? context.settings.set(value, forKey: "pocketEnabled", moduleID: Self.descriptor.id)
    if value { startPocket() } else { stopPocket() }
  }

  func setPocketSensitivity(_ value: Double) {
    guard let model, model.pocketSensitivity != value else { return }
    model.pocketSensitivity = min(max(value, 0), 2)
    try? context.settings.set(model.pocketSensitivity, forKey: "pocketSensitivity", moduleID: Self.descriptor.id)
    guard model.pocketEnabled else { return }
    stopPocket()
    startPocket()
  }

  func startPocket() {
    guard pocket == nil, let model else { return }
    let controller = PocketController(resources: context.resources, sensitivity: model.pocketSensitivity)
    pocket = controller
    context.resources.add(.window) { [weak controller] in controller?.invalidate() }
  }

  func stopPocket() {
    pocket?.invalidate()
    pocket = nil
  }
}

/// Settings → Island → Shelf.
struct IslandPocketRows: View {
  let model: IslandModel?
  let module: IslandModule

  var body: some View {
    Toggle(
      "Shake the pointer while dragging files to open a Pocket",
      isOn: Binding(get: { model?.pocketEnabled ?? false }, set: { module.setPocketEnabled($0) }))
    if model?.pocketEnabled == true {
      Picker(
        "Shake needed",
        selection: Binding(get: { model?.pocketSensitivity ?? 1 }, set: { module.setPocketSensitivity($0) })
      ) {
        Text("Wide").tag(0.0)
        Text("Medium").tag(1.0)
        Text("Small").tag(2.0)
      }
    }
  }
}

/// Settings → Island → Shelf, under "Keep files in the island": the Shelf beside the
/// closed notch, the downloads, the Pocket.
struct IslandShelfExtrasRows: View {
  let model: IslandModel?
  let module: IslandModule

  var body: some View {
    IslandShelfActivityToggle(module: module, isOn: model?.shelfActivityEnabled ?? false)
      .disabled(model?.shelfEnabled != true)
    IslandDownloadsToggle(module: module, isOn: model?.downloadActivityEnabled ?? false)
    IslandDownloadStyleRow(model: model, module: module)
    IslandPocketRows(model: model, module: module)
  }
}
