// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

// WidgetScripts: runs the scripts of the widgets made by Claude (DESIGN.md §2.1.14) in
// Apple's sandbox, without files or network. launchd starts it at the first call; it ends
// a few seconds after the last one.

import Foundation
import MadeWidgets
import WidgetScripts

final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
    connection.exportedInterface = NSXPCInterface(with: MadeScriptXPC.self)
    connection.exportedObject = MadeScriptHost()
    connection.resume()
    return true
  }
}

let delegate = ListenerDelegate()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
