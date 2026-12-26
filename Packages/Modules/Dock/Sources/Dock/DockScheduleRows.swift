// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import SwiftUI

/// Settings → Dock → Profiles: times when a profile comes in by itself, on chosen days
/// (DockFix's schedule).
struct DockScheduleRows: View {
  let module: DockModule
  let profiles: DockProfiles
  let reload: () -> Void
  private let calendar = Calendar.current

  var body: some View {
    ForEach(profiles.schedule) { time in
      row(time)
    }
    HStack {
      Spacer()
      Button("Add a Time") {
        guard let profile = profiles.list.first(where: { $0.id != profiles.active }) ?? profiles.list.first
        else { return }
        set(profiles.schedule + [DockProfileTime(profile: profile.id, minute: 9 * 60, weekdays: DockSchedule.weekdays)])
      }
    }
  }

  private func row(_ time: DockProfileTime) -> some View {
    HStack(spacing: TsukumoTokens.Spacing.sm) {
      DatePicker(
        "At",
        selection: Binding(
          get: { date(of: time.minute) },
          set: { new in update(time) { $0.minute = minute(of: new) } }),
        displayedComponents: .hourAndMinute
      )
      .fixedSize()
      days(time)
      Picker("Use", selection: Binding(get: { time.profile }, set: { id in update(time) { $0.profile = id } })) {
        ForEach(profiles.list) { profile in
          Text(verbatim: profile.name).tag(profile.id)
        }
      }
      Button {
        set(profiles.schedule.filter { $0.id != time.id })
      } label: {
        Image(systemName: "minus.circle")
          .accessibilityLabel(Text("Remove This Time"))
      }
      .buttonStyle(.borderless)
      .help(Text("Remove This Time"))
    }
  }

  private func days(_ time: DockProfileTime) -> some View {
    Menu(DockSchedule.daysLabel(time.weekdays, calendar: calendar)) {
      Button("Every Day") { update(time) { $0.weekdays = [] } }
      Button("Weekdays") { update(time) { $0.weekdays = DockSchedule.weekdays } }
      Button("Weekends") { update(time) { $0.weekdays = DockSchedule.weekend } }
      Divider()
      ForEach(DockSchedule.order(calendar), id: \.self) { day in
        Toggle(
          calendar.weekdaySymbols[day - 1],
          isOn: Binding(
            get: { time.weekdays.isEmpty || time.weekdays.contains(day) },
            set: { on in update(time) { $0.weekdays = DockSchedule.toggling(day, on: on, in: $0.weekdays) } }))
      }
    }
    .fixedSize()
  }

  private func update(_ time: DockProfileTime, _ change: (inout DockProfileTime) -> Void) {
    var times = profiles.schedule
    guard let index = times.firstIndex(where: { $0.id == time.id }) else { return }
    change(&times[index])
    set(times)
  }

  private func set(_ times: [DockProfileTime]) {
    module.setSchedule(times)
    reload()
  }

  private func date(of minute: Int) -> Date {
    calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
  }

  private func minute(of date: Date) -> Int {
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
  }
}
