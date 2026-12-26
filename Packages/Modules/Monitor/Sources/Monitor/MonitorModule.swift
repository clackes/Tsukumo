// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import Observation
import SwiftUI

@MainActor
@Observable
public final class MonitorModel {
  public private(set) var cpuPercent: Double?
  public private(set) var memoryUsedBytes: UInt64 = 0
  public private(set) var memoryTotalBytes: UInt64 = 0
  public private(set) var receivedBytesPerSecond: Double?
  public private(set) var sentBytesPerSecond: Double?
  /// Bytes since each physical interface came up (for the built-in ones, since startup).
  private(set) var totalReceivedBytes: UInt64?
  private(set) var totalSentBytes: UInt64?
  /// The primary interface's IPv4 address, read when the popover or panel tab opens.
  var localAddress: String?
  public private(set) var diskUsedBytes: UInt64 = 0
  public private(set) var diskTotalBytes: UInt64 = 0
  public private(set) var battery: BatteryReading?
  /// Read only while the popover or Settings are visible.
  public internal(set) var temperature: TemperatureReading?
  /// GPU load and watts, only while the popover, the panel tab or Settings are open.
  public internal(set) var power: PowerReading?
  /// The busiest apps, only while the popover or the panel tab is open; `nil` while
  /// the first interval is being measured.
  var topApps: [AppUsage]?
  /// Disk reads and writes per second, only while a Disk Activity widget shows.
  let diskActivity = DiskActivityModel()
  /// Latest samples for the popover sparklines: they fill only when
  /// a sample arrives, without timers.
  static let historyCapacity = 60
  private(set) var cpuHistory = RingBuffer<Double>(capacity: MonitorModel.historyCapacity)
  private(set) var networkHistory = RingBuffer<NetworkRate>(capacity: MonitorModel.historyCapacity)

  private var previous: SystemMetricsSample?
  private var previousNetwork: (at: ContinuousClock.Instant, counters: [String: NetworkCounters])?
  /// Three times the sampler's slowest cadence (10 s in Low Power Mode).
  static let longestInterval: Double = 30

  /// After a pause (hidden item, user switch) it restarts from zero: no averages over the gap.
  func resetBaseline() {
    previous = nil
    previousNetwork = nil
    cpuPercent = nil
    receivedBytesPerSecond = nil
    sentBytesPerSecond = nil
    cpuHistory.removeAll()
    networkHistory.removeAll()
  }

  func update(_ sample: SystemMetricsSample) {
    if let previous {
      let seconds = (sample.timestamp - previous.timestamp).timeInterval
      if seconds > Self.longestInterval {
        // After sleep or screen lock the interval spans hours: the average would say
        // nothing. The sample is discarded, we restart from this one and the old values,
        // now false, do not stay on screen.
        cpuPercent = nil
      } else if seconds > 0 {
        if previous.cpuTicks.count == sample.cpuTicks.count, sample.cpuTicks.count >= 4 {
          // Ticks are 32-bit counters that wrap around: the difference is modular.
          let deltas = zip(previous.cpuTicks, sample.cpuTicks).map { UInt64($1 &- $0) }
          let total = deltas.reduce(0, +)
          let idle = deltas[2]
          cpuPercent = total > 0 ? Double(total - min(idle, total)) / Double(total) * 100 : nil
          if let cpuPercent { cpuHistory.append(cpuPercent) }
        }
      }
    }
    updateNetwork(sample)
    memoryUsedBytes = sample.memoryUsedBytes
    memoryTotalBytes = sample.memoryTotalBytes
    diskUsedBytes = sample.diskUsedBytes
    diskTotalBytes = sample.diskTotalBytes
    battery = sample.battery
    previous = sample
  }

  /// Network speed from per-interface counters. A failed read changes
  /// neither the values nor the reference.
  private func updateNetwork(_ sample: SystemMetricsSample) {
    guard let counters = sample.network else { return }
    defer { previousNetwork = (sample.timestamp, counters) }
    totalReceivedBytes = counters.values.reduce(0) { $0 &+ $1.received }
    totalSentBytes = counters.values.reduce(0) { $0 &+ $1.sent }
    guard let previousNetwork else { return }
    let seconds = (sample.timestamp - previousNetwork.at).timeInterval
    if seconds > Self.longestInterval {
      receivedBytesPerSecond = nil
      sentBytesPerSecond = nil
    } else if seconds > 0 {
      let delta = Self.networkDelta(from: previousNetwork.counters, to: counters)
      receivedBytesPerSecond = Double(delta.received) / seconds
      sentBytesPerSecond = Double(delta.sent) / seconds
      networkHistory.append(NetworkRate(received: Double(delta.received) / seconds, sent: Double(delta.sent) / seconds))
    }
  }

  /// Bytes exchanged between two reads, interface by interface: new
  /// interfaces are ignored (there is no starting point) and a counter that drops
  /// (interface recreated) produces neither a negative nor a huge difference.
  static func networkDelta(
    from old: [String: NetworkCounters], to new: [String: NetworkCounters]
  ) -> (received: UInt64, sent: UInt64) {
    var received: UInt64 = 0
    var sent: UInt64 = 0
    for (name, now) in new {
      guard let before = old[name] else { continue }
      if now.received >= before.received { received += now.received - before.received }
      if now.sent >= before.sent { sent += now.sent - before.sent }
    }
    return (received, sent)
  }

  var cpuStatus: String {
    guard let cpuPercent else { return String(localized: "CPU —") }
    return String(localized: "CPU \(Int(cpuPercent.rounded()))%")
  }
}

/// Monitor uses a single status item and a single SharedSampler. The sampler
/// subscribes only during start(); the popover goes to 1 s while open.
@MainActor
public final class MonitorModule: TsukumoModule {
  public nonisolated static let descriptor = ModuleDescriptor(
    id: "monitor",
    nameKey: "Monitor",
    summaryKey: "CPU, memory, disk, battery and network at a glance.",
    guideKey: "The menu bar item shows the readings you choose. Click it for the details.",
    group: .system,
    symbol: "chart.bar.fill",
    tint: .green,
    energyClass: .low
  )

  public private(set) var model: MonitorModel?
  let context: ModuleContext
  private var sampling: SharedSampleSubscription?
  private var samplingToken: ResourceBag.Token?
  private var visibilityObservation: NSKeyValueObservation?
  private var sessionIsActive = true
  private var lastSampleInstant: ContinuousClock.Instant?
  private var statusItem: StatusItemSurface?
  private var alerts: SystemAlerts?
  private let readoutChoice = ReadoutChoice()
  private var notice: ScreenNotice?
  private var popover: StatusPopover?
  private let slowReaders = SlowReaders()
  /// The readings under way: one at a time each, whatever asks for them meanwhile.
  private var temperatureTask: Task<Void, Never>?
  private var topAppsTask: Task<Void, Never>?
  /// Whether something showed the readings at the last change.
  private var wasVisible = false
  private var powerReader: PowerReader?
  private var lastTemperatureRead: ContinuousClock.Instant?
  private var isSettingsVisible = false
  /// Widgets of this module on screen in an island.
  private var visibleWidgets = 0
  /// Monitor's tab open in Tsukumo's menu bar panel.
  private var panelViewers = 0
  /// Widgets always on screen (inside Tsukumo's Dock): sampling at the resting pace.
  private var ambientWidgets = 0
  /// The Activity view a CPU, memory or network widget opened: sampling every second
  /// and the busiest apps, as with the popover.
  private var detailViewers = 0
  /// Temperature widgets inside Tsukumo's Dock: the sensors are read, but slowly.
  private var ambientTemperatureWidgets = 0

  /// Sensors are costly: no more than one read every three seconds while visible, and
  /// one every ten for a temperature widget always on screen in the Dock.
  static let temperatureInterval: Duration = .seconds(3)
  static let ambientTemperatureInterval: Duration = .seconds(10)

  public init(context: ModuleContext) {
    self.context = context
    readoutChoice.readouts =
      context.settings.value(forKey: "readouts", moduleID: Self.descriptor.id) ?? MenuBarReadouts()
    readoutChoice.onChange = { [weak self] readouts in
      try? context.settings.set(readouts, forKey: "readouts", moduleID: Self.descriptor.id)
      // The GPU readout starts or stops the background read.
      self?.visibilityChanged()
      self?.updateStatusItem()
    }
  }

  public func start() async throws {
    let model = MonitorModel()
    self.model = model
    let devices = DeviceBatteryModel(resources: context.resources)
    context.resources.add(.observer) { devices.stop() }
    MonitorWidgets.register(model: model, devices: devices, context: context) { [weak self] presentation, visible in
      guard let self else { return }
      let change = visible ? 1 : -1
      switch presentation {
      case .island: visibleWidgets = max(0, visibleWidgets + change)
      case .ambient: ambientWidgets = max(0, ambientWidgets + change)
      }
      visibilityChanged()
      if visible { sampleIfStale() }
    } viewers: { [weak self] viewer, visible in
      self?.viewerChanged(viewer == .activity ? \.detailViewers : \.ambientTemperatureWidgets, visible)
    }

    statusItem = context.surfaces.makeStatusItem(
      autosaveName: "tsukumo.monitor",
      content: StatusItemContent(symbol: Self.descriptor.symbol, accessibilityLabel: String(localized: "Monitor")),
      moduleID: context.moduleID,
      in: context.resources
    )
    // Fixed-width digits: the title does not make the menu bar jiggle at every sample.
    statusItem?.item?.button?.font = .monospacedDigitSystemFont(
      ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    if let button = statusItem?.item?.button {
      let popover = StatusPopover(button: button) { [weak self] in
        AnyView(MonitorPopoverView(model: model) { self?.popover?.close() })
      }
      popover.onVisibilityChange = { [weak self] _ in
        self?.visibilityChanged()
        // The popover must not show a stale value until the next tick.
        self?.sampleIfStale()
      }
      self.popover = popover
      context.resources.add(.window) { popover.invalidate() }
    }

    // Sampling only with the item visible and the session active (fast user switch).
    visibilityObservation = statusItem?.item?.observe(\.isVisible, options: [.new]) { [weak self] _, _ in
      Task { @MainActor in self?.updateSampling() }
    }
    let workspace = NSWorkspace.shared.notificationCenter
    context.resources.addObserver(NSWorkspace.sessionDidResignActiveNotification, center: workspace) { [weak self] in
      self?.sessionIsActive = false
      self?.updateSampling()
    }
    context.resources.addObserver(NSWorkspace.sessionDidBecomeActiveNotification, center: workspace) { [weak self] in
      self?.sessionIsActive = true
      self?.updateSampling()
    }
    context.resources.add(.observer) { [weak self] in self?.visibilityObservation = nil }
    updateSampling()
    await startAlerts()
  }

  private func startAlerts() async {
    let id = Self.descriptor.id
    let settings = context.settings
    let alerts = SystemAlerts(batteryWarning: settings.batteryWarning) { [weak self] alert in self?.show(alert) }
    alerts.preferences = settings.value(forKey: "alerts", moduleID: id) ?? SystemAlerts.Preferences()
    alerts.onChange = { try? settings.set($0, forKey: "alerts", moduleID: id) }
    alerts.start(resources: context.resources)
    self.alerts = alerts
    await listenForAlertButtons()
  }

  /// Beside the notch with the Island on, otherwise as a pill on screen.
  private func show(_ alert: NotchAlert) {
    let notice = self.notice ?? ScreenNotice()
    self.notice = notice
    context.events.notify(alert, fallback: notice)
  }

  public func stop() async {
    alerts = nil
    notice?.close()
    notice = nil
    visibilityObservation = nil
    samplingToken = nil
    sampling = nil
    lastSampleInstant = nil
    releaseTemperatures()
    releaseTopApps()
    wasVisible = false
    powerReader = nil
    isSettingsVisible = false
    visibleWidgets = 0
    panelViewers = 0
    ambientWidgets = 0
    ambientTemperatureWidgets = 0
    detailViewers = 0
    popover = nil
    statusItem = nil
    model = nil
  }

  public var settings: AnyView {
    AnyView(
      MonitorSettingsView(
        model: model, alerts: alerts, batteryWarning: context.settings.batteryWarning, readouts: readoutChoice
      ) { [weak self] visible in
        self?.isSettingsVisible = visible
        self?.visibilityChanged()
      }
    )
  }

  private var isVisible: Bool {
    isSettingsVisible || popover?.isOpen == true || visibleWidgets > 0 || panelViewers > 0 || detailViewers > 0
  }

  /// The popover and the panel tab: they also show the address, the GPU and the watts.
  private var showsTopApps: Bool {
    popover?.isOpen == true || panelViewers > 0
  }

  /// The busiest apps are read for the popover, the panel tab and a widget's Activity.
  private var readsTopApps: Bool {
    showsTopApps || detailViewers > 0
  }

  /// GPU and watts: where they are shown, popover, panel tab and Settings (not the widgets).
  private var showsPower: Bool {
    showsTopApps || isSettingsVisible
  }

  /// The menu bar's GPU readout needs the graphics processor alone, at every sample.
  private var readsPower: Bool {
    showsPower || readoutChoice.readouts.gpu
  }

  /// The tab in Tsukumo's panel: samples at the popover's pace while it is shown.
  public var panel: AnyView? {
    guard let model else { return nil }
    return AnyView(
      MonitorPopoverView(model: model, showsHeader: false)
        .onAppear { [weak self] in self?.viewerChanged(\.panelViewers, true) }
        .onDisappear { [weak self] in self?.viewerChanged(\.panelViewers, false) })
  }

  private func viewerChanged(_ counter: ReferenceWritableKeyPath<MonitorModule, Int>, _ visible: Bool) {
    self[keyPath: counter] = max(0, self[keyPath: counter] + (visible ? 1 : -1))
    visibilityChanged()
    if visible { sampleIfStale() }
  }

  /// While visible it samples every second and reads temperatures right away;
  /// when closed the sensor reader is released.
  private func visibilityChanged() {
    guard model != nil else { return }
    updateSampling()
    sampling?.setCadence(isVisible ? .visible : .background)
    // Only for the first to appear: an island brings five widgets at once, and each of
    // them asked for the sensors again.
    if isVisible, !wasVisible { lastTemperatureRead = nil }
    wasVisible = isVisible
    if isVisible || ambientTemperatureWidgets > 0 {
      readTemperaturesIfDue()
    } else {
      releaseTemperatures()
      model?.temperature = nil
    }
    if !readsPower {
      powerReader = nil
      model?.power = nil
    } else {
      // On open the watts appear at once, not at the next sample.
      readPower()
    }
    if !readsTopApps {
      releaseTopApps()
      model?.topApps = nil
    }
    if !showsTopApps {
      model?.localAddress = nil
    } else if model?.localAddress == nil {
      model?.localAddress = NetworkAddress.primaryIPv4()
    }
  }

  /// The sampler subscription exists only if someone can see the result:
  /// item visible (or popover, Settings or a widget open) and the user's session active.
  private func updateSampling() {
    guard let model else { return }
    let itemVisible = statusItem?.item?.isVisible ?? true
    let shouldSample = sessionIsActive && (itemVisible || isVisible || ambientWidgets > 0)
    if shouldSample, sampling == nil {
      let subscription = context.sampler.subscribe(cadence: isVisible ? .visible : .background) { [weak self] in
        self?.sample()
      }
      sampling = subscription
      samplingToken = context.resources.addSharedSampleSubscription(subscription)
      // After the pause the old reference is no longer valid.
      model.resetBaseline()
      sample()
    } else if !shouldSample, let samplingToken {
      context.resources.cancel(samplingToken)
      self.samplingToken = nil
      sampling = nil
    }
  }

  /// On popover open: if the last sample is more than
  /// a second old, one is taken right away.
  private func sampleIfStale() {
    if let lastSampleInstant, ContinuousClock.now - lastSampleInstant < .seconds(1) { return }
    sample()
  }

  private func readTemperaturesIfDue() {
    guard let model, isVisible || ambientTemperatureWidgets > 0 else { return }
    let now = ContinuousClock.now
    let interval = isVisible ? Self.temperatureInterval : Self.ambientTemperatureInterval
    if let lastTemperatureRead, now - lastTemperatureRead < interval { return }
    guard temperatureTask == nil else { return }
    lastTemperatureRead = now
    temperatureTask = Task { [weak self, weak model, slowReaders] in
      let reading = await slowReaders.temperature()
      guard !Task.isCancelled else { return }
      self?.temperatureTask = nil
      if model?.temperature != reading { model?.temperature = reading }
    }
  }

  private func releaseTemperatures() {
    lastTemperatureRead = nil
    temperatureTask?.cancel()
    temperatureTask = nil
    Task { [slowReaders] in await slowReaders.releaseSensors() }
  }

  private func readTopApps() {
    guard let model, topAppsTask == nil else { return }
    topAppsTask = Task { [weak self, weak model, slowReaders] in
      let apps = await slowReaders.topApps()
      guard !Task.isCancelled else { return }
      self?.topAppsTask = nil
      model?.topApps = apps
    }
  }

  private func releaseTopApps() {
    topAppsTask?.cancel()
    topAppsTask = nil
    Task { [slowReaders] in await slowReaders.releaseProcesses() }
  }

  /// The registry services are looked up at the first read and released when nothing
  /// shows the values any more; the battery is read only where watts are on screen.
  private func readPower() {
    if powerReader == nil { powerReader = PowerReader() }
    model?.power = powerReader?.read(battery: showsPower)
  }

  /// The metrics are a few syscalls: they stay on main (the slow ones are `SlowReaders`'),
  /// without creating a task and a thread hop at every sample.
  private func sample() {
    guard let model else { return }
    lastSampleInstant = .now
    model.update(SystemMetricsReader.read())
    let disk = model.diskTotalBytes > 0 ? model.diskTotalBytes - min(model.diskUsedBytes, model.diskTotalBytes) : nil
    alerts?.sampled(cpuPercent: model.cpuPercent, diskFreeBytes: disk)
    readTemperaturesIfDue()
    model.diskActivity.sample()
    if readsPower { readPower() }
    if readsTopApps { readTopApps() }
    updateStatusItem()
  }

  /// Redraws only if the text changed (`updateIfChanged`).
  private func updateStatusItem() {
    guard let model else { return }
    let readouts = readoutChoice.readouts
    statusItem?.updateIfChanged(
      StatusItemContent(
        symbol: Self.descriptor.symbol,
        title: model.statusTitle(readouts),
        accessibilityLabel: model.accessibilitySummary(readouts)
      )
    )
  }
}

private extension Duration {
  var timeInterval: TimeInterval {
    let value = components
    return TimeInterval(value.seconds) + TimeInterval(value.attoseconds) / 1e18
  }
}
