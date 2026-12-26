// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// Detects a file drag arriving in a zone (near the notch, near a screen edge).
///
/// At rest only a click monitor exists. The drag monitor lives
/// between mouseDown and mouseUp, and the drag pasteboard is read only when the
/// pointer is in the hot zone (DESIGN.md §2.1 shelf, §2.1.2).
@MainActor
public final class FileDragMonitor {
  private let resources: ResourceBag
  private let hotZone: () -> CGRect
  private let onEnter: () -> Void
  private let onEnd: () -> Void
  private var downToken: ResourceBag.Token?
  private var dragToken: ResourceBag.Token?
  private var baseline = 0
  private var lastCheck: TimeInterval = 0
  private var didEnter = false

  public init(
    resources: ResourceBag,
    hotZone: @escaping () -> CGRect,
    onEnter: @escaping () -> Void,
    onEnd: @escaping () -> Void
  ) {
    self.resources = resources
    self.hotZone = hotZone
    self.onEnter = onEnter
    self.onEnd = onEnd
    downToken = try? resources.addGlobalMonitor(matching: .leftMouseDown) { [weak self] _ in self?.begin() }
  }

  public func invalidate() {
    end(notify: false)
    if let downToken { resources.cancel(downToken) }
    downToken = nil
  }

  private func begin() {
    end(notify: false)
    baseline = NSPasteboard(name: .drag).changeCount
    dragToken = try? resources.addGlobalMonitor(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
      if event.type == .leftMouseUp {
        self?.end(notify: true)
      } else {
        self?.dragged()
      }
    }
  }

  private func dragged() {
    guard !didEnter, hotZone().contains(NSEvent.mouseLocation) else { return }
    // At most 30 pasteboard reads per second while staying in the zone.
    let uptime = ProcessInfo.processInfo.systemUptime
    guard uptime - lastCheck >= 1.0 / 30 else { return }
    lastCheck = uptime
    let pasteboard = NSPasteboard(name: .drag)
    guard pasteboard.changeCount != baseline,
      pasteboard.availableType(from: [.fileURL]) != nil
    else { return }
    didEnter = true
    onEnter()
  }

  private func end(notify: Bool) {
    if let dragToken { resources.cancel(dragToken) }
    dragToken = nil
    let entered = didEnter
    didEnter = false
    lastCheck = 0
    if notify, entered { onEnd() }
  }
}
