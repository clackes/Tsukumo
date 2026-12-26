// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MadeWidgets

/// The helper's side of `MadeScriptXPC`: one script at a time, ended by the watchdog when
/// it takes too long or too much memory. An engine cannot be stopped from outside, so the
/// whole process ends; launchd starts a new one for the next call.
public final class MadeScriptHost: NSObject, MadeScriptXPC, @unchecked Sendable {
  private static let queue = DispatchQueue(label: "dev.local.tsukumo.WidgetScripts", qos: .userInitiated)
  private static let lock = NSLock()
  nonisolated(unsafe) private static var waiting = 0
  private static let started = DispatchTime.now()

  public func run(
    _ script: String, call: String, input: String, reply: @escaping @Sendable (String?, String?) -> Void
  ) {
    guard let call = MadeScriptCall(rawValue: call), script.utf8.count <= MadeWidget.scriptLimit,
      input.utf8.count <= MadeScriptService.inputLimit
    else { return reply(nil, "Invalid request") }
    _ = Self.started
    Self.lock.withLock { Self.waiting += 1 }
    Self.queue.async {
      let watchdog = Watchdog { reply(nil, $0) }
      let result = Result { try autoreleasepool { try MadeScriptEngine.run(script, call: call, input: input) } }
      guard watchdog.finish() else { return }
      switch result {
      case .success(let answer): reply(answer, nil)
      case .failure(let error): reply(nil, error.localizedDescription)
      }
      Self.exitWhenIdle()
    }
  }

  /// Five seconds after the last call, but never within eleven of the start: launchd starts
  /// a helper again only ten seconds after the time before, and a click would wait for it.
  private static func exitWhenIdle() {
    lock.withLock { waiting -= 1 }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: max(.now() + 5, started + 11)) {
      if lock.withLock({ waiting }) == 0 { exit(0) }
    }
  }
}

/// Looks at a running script every few hundredths of a second, only while it runs.
private final class Watchdog: @unchecked Sendable {
  private let lock = NSLock()
  private var isOver = false

  init(onStop: @escaping @Sendable (String) -> Void) {
    let end = DispatchTime.now() + MadeScriptService.seconds
    Thread.detachNewThread { [self] in
      while !lock.withLock({ isOver }) {
        let isLate = DispatchTime.now() > end
        if isLate || Self.footprint() > MadeScriptService.memoryLimit {
          guard finish() else { return }
          onStop(
            isLate
              ? "The script took longer than \(Int(MadeScriptService.seconds)) seconds."
              : "The script used too much memory.")
          // Time for the answer to leave.
          Thread.sleep(forTimeInterval: 0.1)
          exit(1)
        }
        Thread.sleep(forTimeInterval: 0.03)
      }
    }
  }

  /// True for the one that gets there first, the script or the watchdog.
  func finish() -> Bool {
    lock.withLock {
      defer { isOver = true }
      return !isOver
    }
  }

  private static func footprint() -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let status = withUnsafeMutablePointer(to: &info) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return status == KERN_SUCCESS ? info.phys_footprint : 0
  }
}
