// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import ModuleKit
import Synchronization
import Testing

@testable import Tools

private final class FakeBackend: EventTapBackend, InstalledTap {
  let dispatch = Mutex<InputTapDispatch?>(nil)

  func install(kind: TapKind, mask: CGEventMask, dispatch: @escaping InputTapDispatch) -> (any InstalledTap)? {
    self.dispatch.withLock { $0 = dispatch }
    return self
  }

  func uninstall() {}
}

@MainActor
@Suite("Cleaning Mode")
struct CleaningModeTests {
  /// ⌘⇥ and ⌘Q arrive as keys, volume as a system event: the modules that answer them
  /// subscribed before the cleaning began.
  @Test(
    "keys, modifiers and media keys stop at the lock, even for modules subscribed earlier",
    arguments: [CGEventType.keyDown, .keyUp, .flagsChanged, CGEventType(rawValue: 14)].compactMap { $0?.rawValue })
  func locksEverything(rawType: UInt32) throws {
    let backend = FakeBackend()
    let taps = InputTapService(backend: backend)
    let reached = Mutex(0)
    let module = try taps.subscribe(.active, mask: CleaningMode.mask) { _, event in
      reached.withLock { $0 += 1 }
      return event
    }
    let lock = try CleaningMode.lock(taps)
    let type = try #require(CGEventType(rawValue: rawType))
    let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 48, keyDown: true))
    let dispatch = try #require(backend.dispatch.withLock { $0 })
    #expect(dispatch(type, event) == nil)
    #expect(reached.withLock { $0 } == 0)
    lock.cancel()
    #expect(dispatch(type, event) != nil)
    #expect(reached.withLock { $0 } == 1)
    module.cancel()
  }
}
