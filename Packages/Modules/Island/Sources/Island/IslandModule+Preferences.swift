// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import Foundation
import ModuleKit

extension IslandModule {
  func setEventLeadMinutes(_ minutes: Int) {
    guard CalendarLogic.leadMinutes.contains(minutes) else { return }
    model?.eventLeadMinutes = minutes
    calendar?.lead = TimeInterval(minutes * 60)
    try? context.settings.set(minutes, forKey: "eventLeadMinutes", moduleID: Self.descriptor.id)
  }

  func setEventsNeedLink(_ value: Bool) {
    model?.eventsNeedLink = value
    try? context.settings.set(value, forKey: "eventsNeedLink", moduleID: Self.descriptor.id)
  }

  /// The saved choices, read once at start; missing keys keep their default.
  func loadPreferences(into model: IslandModel) {
    let id = Self.descriptor.id
    // The old boolean preference counts as the initial choice.
    let legacyHover: Bool = context.settings.value(forKey: "expandOnHover", moduleID: id) ?? true
    model.activation = context.settings.value(forKey: "activation", moduleID: id) ?? (legacyHover ? .hover : .click)
    model.waitsForTyping = context.settings.value(forKey: "waitsForTyping", moduleID: id) ?? true
    model.opensWithHaptic = context.settings.value(forKey: "opensWithHaptic", moduleID: id) ?? false
    model.lyricsEnabled = context.settings.value(forKey: "lyricsEnabled", moduleID: id) ?? false
    model.showCharging = context.settings.value(forKey: "showCharging", moduleID: id) ?? true
    model.showTrackChanges = context.settings.value(forKey: "showTrackChanges", moduleID: id) ?? true
    model.trackChangePeeks = context.settings.value(forKey: "trackChangePeeks", moduleID: id) ?? false
    model.hidesMusicInFront = context.settings.value(forKey: "hidesMusicInFront", moduleID: id) ?? false
    model.hidesInFullScreen = context.settings.value(forKey: "hidesInFullScreen", moduleID: id) ?? false
    model.idleTimeout = IslandHoverDelays.clampedIdle(context.settings.value(forKey: "idleTimeout", moduleID: id) ?? 10)
    model.openDelay = IslandHoverDelays.clampedOpen(context.settings.value(forKey: "openDelay", moduleID: id) ?? 0)
    model.closeDelay = IslandHoverDelays.clampedClose(context.settings.value(forKey: "closeDelay", moduleID: id) ?? 0)
    let lead: Int = context.settings.value(forKey: "eventLeadMinutes", moduleID: id) ?? 5
    model.eventLeadMinutes = CalendarLogic.leadMinutes.contains(lead) ? lead : 5
    model.eventsNeedLink = context.settings.value(forKey: "eventsNeedLink", moduleID: id) ?? false
    model.sizeOffsets = (context.settings.value(forKey: "sizeOffsets", moduleID: id) ?? IslandSizeOffsets.zero).clamped
    model.swipeChangesTrack = context.settings.value(forKey: "swipeChangesTrack", moduleID: id) ?? true
    model.invertsTrackSwipe = context.settings.value(forKey: "invertsTrackSwipe", moduleID: id) ?? false
    model.lockEnabled = context.settings.value(forKey: "lockEnabled", moduleID: id) ?? true
    model.lockScreenEnabled = context.settings.value(forKey: "lockScreenEnabled", moduleID: id) ?? false
    model.lockMediaEnabled = context.settings.value(forKey: "lockMediaEnabled", moduleID: id) ?? false
    model.lockLyricsEnabled = context.settings.value(forKey: "lockLyricsEnabled", moduleID: id) ?? false
    model.lockBackdropEnabled = context.settings.value(forKey: "lockBackdropEnabled", moduleID: id) ?? false
    model.hudEnabled = context.settings.value(forKey: "hudEnabled", moduleID: id) ?? false
    model.hudStyle = context.settings.value(forKey: "hudStyle", moduleID: id) ?? .row
    model.haloEnabled = context.settings.value(forKey: "haloEnabled", moduleID: id) ?? false
    model.look = .savedForNotch(in: context.settings, moduleID: id)
    model.animationSpeed = context.settings.value(forKey: "animationSpeed", moduleID: id) ?? .standard
    model.playbackIndicator = context.settings.value(forKey: "playbackIndicator", moduleID: id) ?? .waveform
    model.playbackPicture = context.settings.value(forKey: "playbackPicture", moduleID: id)
    model.shelfEnabled = context.settings.value(forKey: "shelfEnabled", moduleID: id) ?? true
    model.shelfActivityEnabled = context.settings.value(forKey: "shelfActivityEnabled", moduleID: id) ?? false
    model.downloadActivityEnabled = context.settings.value(forKey: "downloadActivityEnabled", moduleID: id) ?? false
    model.downloadStyle = context.settings.value(forKey: "downloadStyle", moduleID: id) ?? .ring
    model.pocketEnabled = context.settings.value(forKey: "pocketEnabled", moduleID: id) ?? false
    model.pocketSensitivity = min(max(context.settings.value(forKey: "pocketSensitivity", moduleID: id) ?? 1.0, 0), 2)
    model.shelf = Shelf.items(from: context.settings.value(forKey: "shelf", moduleID: id) ?? [])
  }
}
