// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AVFoundation
import AppKit
import DesignSystem
import ModuleKit
import Observation
import SwiftUI

/// The camera, used only on its own queue (starting and stopping block).
final class CameraSession: @unchecked Sendable {
  let session = AVCaptureSession()
  private let queue = DispatchQueue(label: "dev.tsukumo.islands.mirror")
  private var isConfigured = false

  func start(completion: @escaping @Sendable (Bool) -> Void) {
    queue.async { [self] in
      if !isConfigured { isConfigured = configure() }
      guard isConfigured else { return completion(false) }
      if !session.isRunning { session.startRunning() }
      completion(session.isRunning)
    }
  }

  func stop() {
    queue.async { [self] in
      if session.isRunning { session.stopRunning() }
    }
  }

  private func configure() -> Bool {
    guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device)
    else { return false }
    session.beginConfiguration()
    session.sessionPreset = .medium
    if session.canAddInput(input) { session.addInput(input) }
    session.commitConfiguration()
    return !session.inputs.isEmpty
  }
}

/// A mirror in an island (DESIGN.md §2.1.5): the camera turns on only when the user
/// presses the button and off when the widget goes away or the user stops it.
@MainActor
@Observable
final class MirrorModel {
  enum State: Equatable {
    case off, starting, on, denied, unavailable
  }

  private(set) var state = State.off
  @ObservationIgnored let camera = CameraSession()

  func start() {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized:
      run()
    case .notDetermined:
      // macOS asks: the widget waits instead of offering the button again.
      state = .starting
      Task {
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        guard state == .starting else { return }
        if granted { run() } else { state = .denied }
      }
    default:
      state = .denied
    }
  }

  func stop() {
    guard state == .on || state == .starting else { return }
    camera.stop()
    state = .off
  }

  private func run() {
    state = .starting
    camera.start { [weak self] running in
      Task { @MainActor in
        guard let self else { return }
        if self.state == .starting {
          self.state = running ? .on : .unavailable
        } else if running {
          // Stopped while it was starting: the camera must not stay on.
          self.camera.stop()
        }
      }
    }
  }
}

struct MirrorWidget: View {
  let size: WidgetSize
  let model: MirrorModel
  @Environment(\.widgetCornerRadius) private var radius

  var body: some View {
    Group {
      if model.state == .on {
        CameraPreview(session: model.camera.session)
          // A mirror: left is left.
          .scaleEffect(x: -1, y: 1)
          .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
          .overlay(alignment: .topTrailing) { stopButton }
      } else {
        WidgetTile(symbol: "person.crop.square", title: Text("Mirror"), tint: .indigo) { idle }
      }
    }
    .onDisappear { model.stop() }
  }

  @ViewBuilder private var idle: some View {
    switch model.state {
    case .denied:
      Text("Allow the camera for Tsukumo in Privacy & Security.")
        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    case .unavailable:
      Text("No camera available.").font(.caption2).foregroundStyle(.secondary)
    case .starting:
      ProgressView().controlSize(.small)
    case .off, .on:
      Button {
        model.start()
      } label: {
        Label("Look", systemImage: "camera.fill")
          .font(.caption.weight(.semibold))
          .padding(.horizontal, 10)
          .padding(.vertical, 5)
          .background(.indigo.opacity(0.35), in: Capsule())
      }
      .buttonStyle(.plain)
    }
  }

  private var stopButton: some View {
    Button {
      model.stop()
    } label: {
      Image(systemName: "xmark")
        .font(.system(size: 9, weight: .bold))
        .frame(width: 20, height: 20)
        .background(.black.opacity(0.5), in: Circle())
    }
    .buttonStyle(.plain)
    .padding(6)
    .help(Text("Turn off the camera"))
    .accessibilityLabel(Text("Turn off the camera"))
  }
}

/// The camera's picture, drawn by the system layer (no frames through our code).
private struct CameraPreview: NSViewRepresentable {
  let session: AVCaptureSession

  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    let layer = AVCaptureVideoPreviewLayer(session: session)
    layer.videoGravity = .resizeAspectFill
    view.layer = layer
    view.wantsLayer = true
    return view
  }

  func updateNSView(_ nsView: NSView, context: Context) {}
}

extension IslandsModule {
  /// The camera mirror: the camera turns on only at the button, and off with the module.
  func registerMirrorWidget() {
    let mirror = MirrorModel()
    context.resources.add(.other) { mirror.stop() }
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.mirror", nameKey: "Mirror", symbol: "person.crop.square", sizes: [.large, .wide],
        moduleID: context.moduleID),
      in: context.resources
    ) { MirrorWidget(size: $0, model: mirror) }
  }
}
