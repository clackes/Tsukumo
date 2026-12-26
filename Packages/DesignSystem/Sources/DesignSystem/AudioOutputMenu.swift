// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import CoreAudio
import MediaKit

/// List of audio outputs as a system menu under the pointer.
@MainActor
public enum AudioOutputMenu {
  public static func show() {
    let menu = NSMenu()
    let current = AudioOutputs.current()
    for output in AudioOutputs.list() {
      let item = NSMenuItem(title: output.name, action: #selector(OutputMenuTarget.pick(_:)), keyEquivalent: "")
      item.target = OutputMenuTarget.shared
      item.representedObject = NSNumber(value: output.id)
      item.state = output.id == current?.id ? .on : .off
      item.image = NSImage(systemSymbolName: output.symbol, accessibilityDescription: nil)
      menu.addItem(item)
    }
    // Synchronous: returns when the menu closes.
    menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
  }
}

@MainActor
private final class OutputMenuTarget: NSObject {
  static let shared = OutputMenuTarget()

  @objc func pick(_ sender: NSMenuItem) {
    guard let id = (sender.representedObject as? NSNumber)?.uint32Value else { return }
    AudioOutputs.select(AudioObjectID(id))
  }
}
