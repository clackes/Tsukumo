// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// One command run to its end because the user asked for it, never on a schedule
/// (DESIGN.md §5.2): what it printed and how it ended. Its errors are not kept.
enum CommandRun {
  struct Outcome: Sendable {
    let status: Int32
    let output: Data
  }

  /// `Process` may be stopped from any thread.
  private final class Running: @unchecked Sendable {
    let process = Process()
    func stop() { if process.isRunning { process.terminate() } }
  }

  /// Nil when it could not start, or was cancelled. Past `limit` it is stopped.
  static func run(_ executable: URL, _ arguments: [String], limit: Duration? = nil) async -> Outcome? {
    let running = Running()
    let process = running.process
    let pipe = Pipe()
    process.executableURL = executable
    process.arguments = arguments
    process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard !Task.isCancelled, (try? process.run()) != nil else { return nil }
    let timeout = limit.map { limit in
      Task {
        try await Task.sleep(for: limit)
        running.stop()
      }
    }
    defer { timeout?.cancel() }
    let outcome = await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        // Waits on a thread of its own: a shortcut may take minutes.
        DispatchQueue.global(qos: .userInitiated).async {
          let output = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
          running.process.waitUntilExit()
          continuation.resume(returning: Outcome(status: running.process.terminationStatus, output: output))
        }
      }
    } onCancel: {
      running.stop()
    }
    return Task.isCancelled ? nil : outcome
  }
}
