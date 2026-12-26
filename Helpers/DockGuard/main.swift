// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

// DockGuard: started by the Dock module while Apple's Dock is hidden. It waits for
// Tsukumo to exit and, if the journal is still there (a crash or a kill), gives
// Apple's Dock back (DESIGN.md §2.2.3, spike D0). A clean quit deletes the journal
// first and then ends this process. Usage: DockGuard <pid> <journal path>

import DockSystem
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 3, let pid = pid_t(arguments[1]) else {
  FileHandle.standardError.write(Data("usage: DockGuard <pid> <journal>\n".utf8))
  exit(64)
}
SystemDock.guardDock(watching: pid, journalURL: URL(fileURLWithPath: arguments[2]))
