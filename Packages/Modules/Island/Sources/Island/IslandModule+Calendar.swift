// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import EventKit
import Foundation
import ModuleKit

/// The calendar's next event in the closed notch (its "in N min" activity) and the
/// coming ones for the Up Next widget; moved out of IslandModule.swift for room.
extension IslandModule {
  /// Turning on the calendar is the only point from which the access request starts.
  func setCalendarEnabled(_ value: Bool) {
    guard let model, model.calendarEnabled != value else { return }
    model.calendarEnabled = value
    try? context.settings.set(value, forKey: "calendarEnabled", moduleID: Self.descriptor.id)
    guard value else {
      calendar?.stop()
      calendar = nil
      model.nextEvent = nil
      model.upcomingEvents = []
      model.eventsToday = 0
      update()
      return
    }
    guard CalendarSource.access == .notDetermined else {
      startCalendar()
      return
    }
    let task = Task { [weak self] in
      _ = try? await EKEventStore().requestFullAccessToEvents()
      guard !Task.isCancelled else { return }
      self?.startCalendar()
    }
    context.resources.addTask(task)
  }

  func startCalendar() {
    guard let model, model.calendarEnabled else { return }
    model.calendarAccess = CalendarSource.access
    guard calendar == nil, model.calendarAccess == .granted else { return }
    let source = CalendarSource(resources: context.resources) { [weak self] snapshot in
      self?.calendarChanged(snapshot)
    }
    calendar = source
    source.lead = TimeInterval(model.eventLeadMinutes * 60)
    source.start()
  }

  func calendarChanged(_ snapshot: CalendarSnapshot) {
    guard let model else { return }
    if model.upcomingEvents != snapshot.upcoming { model.upcomingEvents = snapshot.upcoming }
    if model.eventsToday != snapshot.eventsToday { model.eventsToday = snapshot.eventsToday }
    eventChanged(snapshot.next)
  }

  func eventChanged(_ event: UpcomingEvent?) {
    guard let model else { return }
    model.nextEvent = event
    update()
    guard let event, event.id != announcedEventID, !(model.eventsNeedLink && event.joinURL == nil),
      let minutes = CalendarLogic.minutesUntilStart(
        of: event, now: Date(), lead: TimeInterval(model.eventLeadMinutes * 60))
    else { return }
    announcedEventID = event.id
    show(.event(title: event.title, minutes: minutes), for: Self.eventActivityDuration)
  }
}
