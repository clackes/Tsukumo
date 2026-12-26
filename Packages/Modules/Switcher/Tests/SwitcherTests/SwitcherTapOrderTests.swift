// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import ModuleKit
import Synchronization
import Testing

@testable import Switcher

private final class FakeBackend: EventTapBackend, InstalledTap {
  let dispatch = Mutex<InputTapDispatch?>(nil)

  func install(kind: TapKind, mask: CGEventMask, dispatch: @escaping InputTapDispatch) -> (any InstalledTap)? {
    self.dispatch.withLock { $0 = dispatch }
    return self
  }

  func uninstall() {}
}

@MainActor
@Suite("Switcher: before the other modules")
struct SwitcherTapOrderTests {
  @Test("with the switcher open ⌘Q does not reach a module subscribed earlier; closed, it does")
  func quitStaysWithTheSwitcher() throws {
    let backend = FakeBackend()
    let taps = InputTapService(backend: backend)
    let reached = Mutex<[Int64]>([])
    let other = try taps.subscribe(.active, mask: SwitcherController.mask) { type, event in
      if type == .keyDown { reached.withLock { $0.append(event.getIntegerValueField(.keyboardEventKeycode)) } }
      return event
    }
    let switcher = try SwitcherController.listen(
      taps, keys: KeyBox(SwitcherKeys(trigger: .commandTab)), sink: ActionSink())
    let dispatch = try #require(backend.dispatch.withLock { $0 })
    let press: (CGKeyCode) throws -> CGEvent? = { key in
      let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true))
      event.flags = .maskCommand
      return dispatch(.keyDown, event)
    }
    #expect(try press(12) != nil)
    #expect(reached.withLock { $0 } == [12])
    #expect(try press(48) == nil)
    #expect(try press(12) == nil)
    #expect(reached.withLock { $0 } == [12])
    switcher.cancel()
    other.cancel()
  }
}
