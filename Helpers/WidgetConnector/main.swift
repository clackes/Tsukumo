// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

// WidgetConnector: the local connector between Claude and Tsukumo (DESIGN.md §2.1.14).
// Claude starts it and speaks MCP on the standard streams; it only leaves requests for
// Tsukumo in its folder and reads the answers. No network. Usage: WidgetConnector [folder]

import Foundation
import MadeWidgets

let folder = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }
let server = MadeWidgetServer(exchange: MadeWidgetExchange(folder: folder ?? MadeWidgetExchange.standardFolder))
while let line = readLine(strippingNewline: true) {
  guard let answer = server.answer(to: Data(line.utf8)) else { continue }
  FileHandle.standardOutput.write(answer + Data("\n".utf8))
}
