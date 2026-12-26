// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Darwin

/// What Activity Monitor's tile shows, as DockFix's live icon for it: the app's own
/// icon, the processor's or the graphics processor's recent history, the memory in use,
/// the processor's temperature, or the network's or the disks' traffic. Apple's Dock shows the
/// icon Activity Monitor draws for itself; Tsukumo's bar cannot, so it draws its own.
enum DockActivityIcon: String, Codable, CaseIterable, Sendable {
  case appIcon, processor, memory, gpu, temperature, network, disk

  static let bundleID = "com.apple.ActivityMonitor"

  var title: String {
    switch self {
    case .appIcon: "App Icon"
    case .processor: "Processor History"
    case .memory: "Memory Used"
    case .gpu: "GPU History"
    case .temperature: "Temperature"
    case .network: "Network Activity"
    case .disk: "Disk Activity"
    }
  }
}

/// The processor's and the memory's load, read by the Dock for that icon only.
enum SystemLoad {
  /// User, system, idle and nice ticks since boot, summed over the cores.
  static func cpuTicks() -> [UInt32] {
    var info = host_cpu_load_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
      }
    }
    guard result == KERN_SUCCESS else { return [] }
    return withUnsafeBytes(of: info.cpu_ticks) { Array($0.bindMemory(to: UInt32.self)) }
  }

  /// The busy share between two readings; nil without two of them or time between.
  static func busy(from old: [UInt32], to new: [UInt32]) -> Double? {
    guard old.count >= 4, new.count >= 4 else { return nil }
    // The counters wrap around: the difference is taken modulo 2³².
    let delta = zip(new, old).prefix(4).map { Double($0 &- $1) }
    let total = delta.reduce(0, +)
    guard total > 0 else { return nil }
    return min(max((delta[0] + delta[1] + delta[3]) / total, 0), 1)
  }

  /// The memory in use as Activity Monitor counts it (app memory, wired, compressed),
  /// as a share of the Mac's.
  static func memoryUsed() -> Double {
    var info = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
      }
    }
    let total = Double(ProcessInfo.processInfo.physicalMemory)
    guard result == KERN_SUCCESS, total > 0 else { return 0 }
    let app = Double(info.internal_page_count) - Double(info.purgeable_count)
    let pages = max(app, 0) + Double(info.wire_count) + Double(info.compressor_page_count)
    return min(max(pages * Double(getpagesize()) / total, 0), 1)
  }
}

/// The last readings, newest last.
struct ActivityHistory: Equatable {
  static let length = 20
  private(set) var values: [Double] = []

  mutating func add(_ value: Double) {
    values.append(min(max(value, 0), 1))
    if values.count > Self.length { values.removeFirst(values.count - Self.length) }
  }
}

/// Activity Monitor's tile drawn from the readings, on a black body as its own icon.
enum ActivityIconArt {
  static let green = CGColor(srgbRed: 0.2, green: 0.88, blue: 0.32, alpha: 1)
  static let yellow = CGColor(srgbRed: 1, green: 0.8, blue: 0.2, alpha: 1)
  static let red = CGColor(srgbRed: 1, green: 0.27, blue: 0.23, alpha: 1)

  static func image(
    kind: DockActivityIcon, history: ActivityHistory, memory: Double, rates: RateHistory = RateHistory(),
    celsius: Double? = nil, pixels: CGFloat
  ) -> CGImage? {
    guard kind != .appIcon, let canvas = IconCanvas(pixels: pixels) else { return nil }
    canvas.fillBody(CGColor(gray: 0.06, alpha: 1))
    let body = canvas.body
    let inner = body.insetBy(dx: body.width * 0.13, dy: body.height * 0.15)
    switch kind {
    case .processor, .gpu: drawHistory(history.values, in: inner, context: canvas.context)
    case .memory: drawGauge(memory, label: "\(Int((memory * 100).rounded()))%", in: inner, canvas: canvas)
    case .temperature: drawGauge(gaugeShare(celsius: celsius), label: degrees(celsius), in: inner, canvas: canvas)
    case .network: drawRates(rates, floor: networkFloor, in: inner, context: canvas.context)
    case .disk: drawRates(rates, floor: diskFloor, in: inner, context: canvas.context)
    case .appIcon: break
    }
    return canvas.context.makeImage()
  }

  /// The gauge's colour: green, yellow from 70%, red from 90%, as memory pressure reads.
  static func color(for used: Double) -> CGColor {
    used >= 0.9 ? red : used >= 0.7 ? yellow : green
  }

  /// Columns of green, the newest on the right, as Activity Monitor's CPU History icon.
  private static func drawHistory(_ values: [Double], in rect: CGRect, context: CGContext) {
    let count = ActivityHistory.length
    let pitch = rect.width / CGFloat(count)
    context.setFillColor(CGColor(gray: 1, alpha: 0.07))
    for column in 0..<count {
      context.fill(
        CGRect(x: rect.minX + CGFloat(column) * pitch, y: rect.minY, width: pitch * 0.72, height: rect.height))
    }
    context.setFillColor(green)
    for (index, value) in values.enumerated() where value > 0 {
      let column = count - values.count + index
      let height = max(rect.height * CGFloat(value), 1)
      context.fill(CGRect(x: rect.minX + CGFloat(column) * pitch, y: rect.minY, width: pitch * 0.72, height: height))
    }
  }

  /// A gauge filling from the bottom, with its value under it.
  private static func drawGauge(_ used: Double, label: String, in rect: CGRect, canvas: IconCanvas) {
    let context = canvas.context
    let gauge = CGRect(
      x: rect.midX - rect.width * 0.2, y: rect.minY + rect.height * 0.3, width: rect.width * 0.4,
      height: rect.height * 0.7)
    let radius = gauge.width * 0.18
    context.saveGState()
    context.addPath(CGPath(roundedRect: gauge, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.clip()
    context.setFillColor(CGColor(gray: 1, alpha: 0.1))
    context.fill(gauge)
    context.setFillColor(color(for: used))
    context.fill(CGRect(x: gauge.minX, y: gauge.minY, width: gauge.width, height: gauge.height * CGFloat(used)))
    context.restoreGState()
    canvas.draw(
      label, size: rect.height * 0.19, weight: .semibold, color: CGColor(gray: 1, alpha: 1),
      center: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.12))
  }
}

/// Reads the load every 2 s (the temperature every 10) while Activity Monitor's tile
/// shows a reading; with the app's own icon chosen, or without the app in the bar,
/// nothing runs.
@MainActor
final class ActivityIconSampler {
  /// The temperature costs about 17 ms a read, so it is read as rarely as the Monitor
  /// module does for its widget in the Dock.
  static func interval(for kind: DockActivityIcon) -> Duration { .seconds(kind == .temperature ? 10 : 2) }
  /// The processor's load, or the graphics processor's when that is the reading chosen.
  private(set) var history = ActivityHistory()
  private(set) var memory = 0.0
  /// The network's or the disks' rates, for the reading chosen (`kind`); the other's
  /// counters are not read.
  private(set) var rates = RateHistory()
  /// The processor's temperature, nil without a sensor.
  private(set) var celsius: Double?
  var kind = DockActivityIcon.processor {
    didSet { if kind != oldValue { kindChanged(from: oldValue) } }
  }
  /// Open only while the temperature is the reading chosen.
  private var thermometer: ProcessorThermometer?
  private var onSample: (@MainActor () -> Void)?
  private var ticks: [UInt32] = []
  private var interfaces: [String: ActivityBytes] = [:]
  private var disks: ActivityBytes?
  private var lastRead: ContinuousClock.Instant?
  private var task: Task<Void, Never>?

  var isRunning: Bool { task != nil }

  func start(onSample: @escaping @MainActor () -> Void) {
    guard task == nil else { return }
    self.onSample = onSample
    begin()
  }

  /// The first readings, then one at every interval of the reading chosen.
  private func begin() {
    ticks = SystemLoad.cpuTicks()
    memory = SystemLoad.memoryUsed()
    readCounters()
    readSensors()
    let interval = Self.interval(for: kind)
    task = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: interval, tolerance: interval * 0.15)
        guard !Task.isCancelled, let self else { return }
        self.sample()
        self.onSample?()
      }
    }
  }

  /// Another reading: what the old one kept goes, and the new one starts at its own pace.
  private func kindChanged(from old: DockActivityIcon) {
    resetRates()
    resetSensors()
    // The columns are the processor's every 2 s, save for these two.
    let apart: Set<DockActivityIcon> = [.gpu, .temperature]
    if apart.contains(kind) || apart.contains(old) { history = ActivityHistory() }
    guard let task else { return }
    task.cancel()
    begin()
  }

  func sample() {
    let now = SystemLoad.cpuTicks()
    if kind != .gpu, let busy = SystemLoad.busy(from: ticks, to: now) { history.add(busy) }
    ticks = now
    memory = SystemLoad.memoryUsed()
    readSensors()
    let before = (interfaces, disks, lastRead)
    readCounters()
    guard let then = before.2, let now = lastRead else { return }
    let seconds = (now - then) / .seconds(1)
    let rate: (Double, Double)? =
      switch kind {
      case .network: ActivityCounters.rates(from: before.0, to: interfaces, seconds: seconds)
      case .disk:
        before.1.flatMap { old in disks.flatMap { ActivityCounters.rates(from: old, to: $0, seconds: seconds) } }
      default: nil
      }
    if let rate { rates.add(incoming: rate.0, outgoing: rate.1) }
  }

  /// The counters the chosen reading needs, and when they were read.
  private func readCounters() {
    switch kind {
    case .network: interfaces = ActivityCounters.network()
    case .disk: disks = ActivityCounters.disks()
    default: return
    }
    lastRead = .now
  }

  /// The graphics processor's load or the temperature, only when chosen.
  private func readSensors() {
    switch kind {
    case .gpu:
      if let busy = SystemLoad.gpuBusy() { history.add(busy) }
    case .temperature:
      if thermometer == nil { thermometer = ProcessorThermometer() }
      celsius = thermometer?.read()
    default: break
    }
  }

  private func resetSensors() {
    thermometer = nil
    celsius = nil
  }

  private func resetRates() {
    rates = RateHistory()
    interfaces = [:]
    disks = nil
    lastRead = nil
  }

  func stop() {
    task?.cancel()
    task = nil
    onSample = nil
    history = ActivityHistory()
    resetRates()
    resetSensors()
  }
}

extension DockBarController {
  /// Starts or stops the readings as the choice and the bar's tiles say.
  func updateActivityIcon(kind: DockActivityIcon, tiles: [DockTile]) {
    let shows = kind != .appIcon && tiles.contains { $0.bundleID == DockActivityIcon.bundleID }
    let changed = kind != activityKind
    activityKind = kind
    activitySampler.kind = kind
    if shows {
      activitySampler.start { [weak self] in self?.view.reloadImages(ofBundleIDs: [DockActivityIcon.bundleID]) }
      if changed { view.reloadImages(ofBundleIDs: [DockActivityIcon.bundleID]) }
    } else if activitySampler.isRunning {
      activitySampler.stop()
      view.reloadImages(ofBundleIDs: [DockActivityIcon.bundleID])
    }
  }

  /// Activity Monitor's live picture, nil for every other app or when not reading.
  func activityIcon(bundleID: String, pixels: CGFloat) -> CGImage? {
    guard bundleID == DockActivityIcon.bundleID, activitySampler.isRunning else { return nil }
    let image = ActivityIconArt.image(
      kind: activityKind, history: activitySampler.history, memory: activitySampler.memory,
      rates: activitySampler.rates, celsius: activitySampler.celsius, pixels: pixels)
    return IconShapes.cut(image, to: icons.shape)
  }
}
