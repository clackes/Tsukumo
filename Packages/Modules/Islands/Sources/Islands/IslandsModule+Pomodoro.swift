// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import ModuleKit

extension IslandsModule {
  static let pomodoroPlanKey = "pomodoroPlan"
  static let focusLogKey = "focusLog"

  /// The Pomodoro widget and its card under the notch at the end of each phase (the
  /// usual pill without the Island). The chosen preset is kept.
  func registerPomodoroWidget() {
    let model = PomodoroModel()
    pomodoro = model
    let id = context.moduleID
    let saved: String? = context.settings.value(forKey: Self.pomodoroPlanKey, moduleID: id)
    if let plan = PomodoroPlan.all.first(where: { $0.id == saved }) { model.choose(plan) }
    let settings = context.settings
    model.onPlanChange = { plan in try? settings.set(plan.id, forKey: Self.pomodoroPlanKey, moduleID: id) }
    let focus = FocusLogModel(log: settings.value(forKey: Self.focusLogKey, moduleID: id) ?? FocusLog())
    focus.onChange = { log in try? settings.set(log, forKey: Self.focusLogKey, moduleID: id) }
    model.onPhaseEnd = { [weak self, weak model] ended, next in
      guard let self, let model else { return }
      if ended.phase == .focus { focus.recordSession() }
      let card = PomodoroCard.alert(ended: ended, next: next)
      model.cardID = card.id
      let notice = self.notice ?? ScreenNotice()
      self.notice = notice
      self.context.events.notify(card, fallback: notice)
    }
    context.resources.add(.task) { model.reset() }
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.pomodoro", nameKey: "Pomodoro", symbol: "brain.head.profile", sizes: [.wide, .large],
        moduleID: id),
      in: context.resources
    ) { PomodoroWidget(size: $0, model: model) }
    // Swivora's contribution grid, filled by the focus sessions above.
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.focusgrid", nameKey: "Focus Grid", symbol: "square.grid.3x3.fill",
        sizes: [.large, .wide, .extraWide], moduleID: id),
      in: context.resources
    ) { FocusGridWidget(size: $0, model: focus) }
  }

  /// A press on a Pomodoro card: Start begins the phase waiting.
  func pomodoroResponded(_ response: NotchAlertResponse) {
    guard let pomodoro, PomodoroCard.starts(response, card: pomodoro.cardID) else { return }
    pomodoro.cardID = nil
    pomodoro.start()
  }
}
