// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ModuleKit

// MARK: AirDrop from the shelf

extension IslandModule {
  /// Opens the system's AirDrop picker for `urls`. While it is open the shelf's zone
  /// says to choose the recipient; once the files went it shows a check for a moment.
  func sendWithAirDrop(_ urls: [URL]) {
    guard let model else { return }
    let session = AirDropSession { [weak self] sent in self?.airDropEnded(sent: sent) }
    guard Shelf.airDrop(urls, session: session) else { return }
    airDropSession = session
    setAirDropStatus(.choosing, model: model, for: AirDropStatus.choosingLimit)
  }

  private func airDropEnded(sent: Bool) {
    airDropSession = nil
    guard let model else { return }
    setAirDropStatus(sent ? .sent : .idle, model: model, for: AirDropStatus.sentDuration)
  }

  /// Shows `status`, and goes back to idle after `duration` unless something else
  /// came first.
  private func setAirDropStatus(_ status: AirDropStatus, model: IslandModel, for duration: Duration) {
    model.airDropStatus = status
    if let airDropTimer { context.resources.cancel(airDropTimer) }
    airDropTimer = nil
    guard status != .idle else { return }
    airDropTimer = context.resources.addTask(
      Task { [weak self, weak model] in
        try? await Task.sleep(for: duration)
        guard !Task.isCancelled, let model, model.airDropStatus == status else { return }
        model.airDropStatus = .idle
        self?.airDropSession = nil
      })
  }
}
