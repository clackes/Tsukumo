// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import ModuleKit
import Testing

@testable import Tools

@MainActor
@Suite("Tools: quit on close")
struct QuitOnCloseTests {
  @Test("only the active app with no window anywhere quits, and never behind the lock screen")
  func decision() {
    #expect(QuitOnClose.shouldQuit(windowsHere: 0, windowsElsewhere: 0, isActive: true, isUnlocked: true))
    #expect(!QuitOnClose.shouldQuit(windowsHere: 1, windowsElsewhere: 0, isActive: true, isUnlocked: true))
    #expect(!QuitOnClose.shouldQuit(windowsHere: 0, windowsElsewhere: 1, isActive: true, isUnlocked: true))
    #expect(!QuitOnClose.shouldQuit(windowsHere: nil, windowsElsewhere: 0, isActive: true, isUnlocked: true))
    #expect(!QuitOnClose.shouldQuit(windowsHere: 0, windowsElsewhere: 0, isActive: false, isUnlocked: true))
    #expect(!QuitOnClose.shouldQuit(windowsHere: 0, windowsElsewhere: 0, isActive: true, isUnlocked: false))
  }

  @Test("an empty list watches nothing and stays off; clearing the list removes the listeners")
  func idle() {
    let bag = ResourceBag()
    let quit = QuitOnClose(resources: bag)
    var saved: [[String]] = []
    quit.onChange = { saved.append($0) }
    quit.start()
    #expect(bag.isEmpty)
    #expect(quit.status == .off)
    quit.apps = ["dev.local.none"]
    #expect(quit.status != .off)
    #expect(!bag.isEmpty)
    quit.apps = []
    #expect(bag.isEmpty)
    #expect(quit.status == .off)
    #expect(saved == [["dev.local.none"], []])
    quit.stop()
    bag.close()
  }
}
