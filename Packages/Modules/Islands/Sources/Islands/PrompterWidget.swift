// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import DesignSystem
import ModuleKit
import SwiftUI

/// The Prompter widget (2×2 and 4×2, the notch island's page size): the text, then
/// play or pause, slower and faster, back to the start, and a pencil to edit it. The
/// text is kept in its own file, as the note is.
struct PrompterWidget: View {
  let size: WidgetSize
  let model: PrompterModel
  @Bindable var script: NotesModel
  @State private var isEditing = false

  var body: some View {
    WidgetTile(symbol: "text.aligncenter", title: Text("Prompter"), tint: .teal) {
      VStack(alignment: .leading, spacing: 4) {
        if isEditing || script.text.isEmpty {
          editor
        } else {
          PrompterStage(
            model: model, text: script.text, fontSize: CGFloat(model.textSize.points(wide: size.columns > 2)))
        }
        controls
      }
    }
  }

  private var editor: some View {
    TextEditor(text: $script.text)
      .font(.system(size: 12))
      .scrollContentBackground(.hidden)
      .scrollIndicators(.never)
      .overlay(alignment: .topLeading) {
        if script.text.isEmpty {
          Text("Write or paste what to read…").font(.system(size: 12)).foregroundStyle(.tertiary)
            .padding(.leading, 5)
            .allowsHitTesting(false)
        }
      }
  }

  private var controls: some View {
    HStack(spacing: 4) {
      button(isEditing ? "checkmark" : "pencil", label: isEditing ? "Done" : "Edit") {
        model.reset()
        isEditing.toggle()
      }
      .disabled(script.text.isEmpty && !isEditing)
      Spacer(minLength: 0)
      if isEditing { sizeControls } else { speedControls }
      Spacer(minLength: 0)
      button("backward.end.fill", label: "Back to the Start") { model.reset() }
      button(model.isRunning ? "pause.fill" : "play.fill", label: model.isRunning ? "Pause" : "Play", filled: true) {
        if model.isRunning { model.pause() } else { model.play() }
      }
    }
    .disabled(isEditing && script.text.isEmpty)
  }

  @ViewBuilder private var speedControls: some View {
    button("minus", label: "Slower") { model.setSpeed(model.speed - PrompterModel.speedStep) }
    value(Text(verbatim: "\(Int(model.speed))"), label: Text("Speed \(Int(model.speed))"))
    button("plus", label: "Faster") { model.setSpeed(model.speed + PrompterModel.speedStep) }
  }

  /// While editing, the speed's place goes to the text's size.
  @ViewBuilder private var sizeControls: some View {
    button("textformat.size.smaller", label: "Smaller Text") { model.stepTextSize(-1) }
    value(Text(verbatim: model.textSize.letter), label: Text("Text size"))
    button("textformat.size.larger", label: "Larger Text") { model.stepTextSize(1) }
  }

  private func value(_ text: Text, label: Text) -> some View {
    text
      .font(.system(size: 10, weight: .semibold))
      .monospacedDigit()
      .foregroundStyle(.secondary)
      .frame(minWidth: 16)
      .accessibilityLabel(label)
  }

  private func button(
    _ symbol: String, label: LocalizedStringKey, filled: Bool = false, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 9, weight: .bold))
        .foregroundStyle(.white)
        .frame(width: 22, height: 22)
        .background(filled ? AnyShapeStyle(.teal) : AnyShapeStyle(.white.opacity(0.14)), in: Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(label))
  }
}

/// The text rising, clipped to the widget, with the countdown over it. It redraws only
/// while running; the model's single sleep stops it at the end.
private struct PrompterStage: View {
  let model: PrompterModel
  let text: String
  let fontSize: CGFloat

  var body: some View {
    GeometryReader { box in
      TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !model.isRunning)) { context in
        ZStack(alignment: .top) {
          Text(verbatim: text)
            .font(.system(size: fontSize, weight: .semibold))
            .lineSpacing(3)
            .frame(width: box.size.width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) {
              $0.size.height
            } action: { height in
              model.travel = max(0, Double(height - box.size.height))
            }
            .offset(y: -model.offset(at: context.date))
            .opacity(model.countdownLeft(at: context.date) == nil ? 1 : 0.35)
          if let left = model.countdownLeft(at: context.date) {
            Text(verbatim: "\(left)")
              .font(.system(size: 34, weight: .bold, design: .rounded))
              .monospacedDigit()
              .frame(maxWidth: .infinity, maxHeight: .infinity)
              .contentTransition(.numericText(countsDown: true))
          }
        }
      }
      .frame(width: box.size.width, height: box.size.height, alignment: .top)
      .clipped()
    }
    .accessibilityElement()
    .accessibilityLabel(Text(verbatim: text))
  }
}

extension IslandsModule {
  static let prompterSpeedKey = "prompterSpeed"
  static let prompterTextSizeKey = "prompterTextSize"

  /// The Prompter: one script, one file, shared by every Prompter widget; the speed is kept.
  func registerPrompterWidget() {
    let model = PrompterModel()
    let id = context.moduleID
    let settings = context.settings
    if let speed: Double = settings.value(forKey: Self.prompterSpeedKey, moduleID: id) { model.setSpeed(speed) }
    model.onSpeedChange = { speed in try? settings.set(speed, forKey: Self.prompterSpeedKey, moduleID: id) }
    if let size: PrompterTextSize = settings.value(forKey: Self.prompterTextSizeKey, moduleID: id) {
      model.setTextSize(size)
    }
    model.onTextSizeChange = { size in try? settings.set(size, forKey: Self.prompterTextSizeKey, moduleID: id) }
    let script = NotesModel(
      url: NotesModel.defaultURL.deletingLastPathComponent().appendingPathComponent("prompter.txt"))
    context.resources.add(.other) {
      model.reset()
      script.flush()
    }
    context.widgets.register(
      WidgetDescriptor(
        id: "islands.prompter", nameKey: "Prompter", symbol: "text.aligncenter",
        sizes: [.large, WidgetSize(columns: 4, rows: 2)], moduleID: id),
      in: context.resources
    ) { PrompterWidget(size: $0, model: model, script: script) }
  }
}
