// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import ModuleKit
import SwiftUI
import UniformTypeIdentifiers

/// The latest copies: a click copies one again, a drag takes it elsewhere.
struct ClipboardWidget: View {
  let size: WidgetSize
  let history: ClipboardHistory
  let copy: (ClipboardEntry) -> Void
  let requestAccess: () -> Void
  @State private var copied: UUID?

  var body: some View {
    WidgetTile(symbol: "doc.on.clipboard", title: Text("Clipboard"), tint: .teal) {
      if history.access != .allowed {
        permission
      } else if history.entries.isEmpty {
        Text("Copy something: it shows up here.").font(.caption).foregroundStyle(.secondary)
      } else if size.rows > 1 {
        ScrollView { rows(history.entries) }.scrollIndicators(.never)
      } else {
        rows(Array(history.entries.prefix(2)))
      }
    }
  }

  private var permission: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("macOS asks before Tsukumo reads what you copy.")
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Button(history.access == .denied ? "Open Settings" : "Allow…", action: requestAccess)
        .buttonStyle(.plain)
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.teal)
    }
  }

  private func rows(_ entries: [ClipboardEntry]) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      ForEach(entries) { entry in
        Button {
          copy(entry)
          flash(entry.id)
        } label: {
          ClipboardRow(entry: entry, thumbnail: history.thumbnail(for: entry), isCopied: copied == entry.id)
        }
        .buttonStyle(.plain)
        .help(Text("Copy"))
        .onDrag { Self.provider(for: entry) }
      }
    }
  }

  private func flash(_ id: UUID) {
    withAnimation(.snappy) { copied = id }
    Task {
      try? await Task.sleep(for: .seconds(1.2))
      if copied == id { withAnimation(.snappy) { copied = nil } }
    }
  }

  static func provider(for entry: ClipboardEntry) -> NSItemProvider {
    switch entry.content {
    case .text(let text): return NSItemProvider(object: text as NSString)
    case .link(let url): return NSItemProvider(object: url as NSURL)
    case .files(let urls): return urls.first.flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider()
    case .image(let data, let type):
      let provider = NSItemProvider()
      provider.registerDataRepresentation(forTypeIdentifier: type, visibility: .all) { completion in
        completion(data, nil)
        return nil
      }
      return provider
    case .color: return NSItemProvider(object: entry.preview as NSString)
    }
  }
}

private struct ClipboardRow: View {
  let entry: ClipboardEntry
  let thumbnail: NSImage?
  let isCopied: Bool

  var body: some View {
    HStack(spacing: 6) {
      ClipboardEntryIcon(entry: entry, thumbnail: thumbnail).frame(width: 18, height: 18)
      Text(verbatim: entry.preview).font(.caption).lineLimit(1).truncationMode(.tail)
      Spacer(minLength: 0)
      if isCopied {
        Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(.green)
      }
    }
    .padding(.vertical, 3)
    .padding(.horizontal, 4)
    .background(.white.opacity(isCopied ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    .contentShape(Rectangle())
  }
}

/// What a copy looks like at a glance: its kind, a thumbnail, a file icon or the colour.
struct ClipboardEntryIcon: View {
  let entry: ClipboardEntry
  let thumbnail: NSImage?

  var body: some View {
    switch entry.content {
    case .text:
      Image(systemName: "text.alignleft").font(.caption2).foregroundStyle(.secondary)
    case .link:
      Image(systemName: "link").font(.caption2).foregroundStyle(.blue)
    case .files(let urls):
      Image(nsImage: NSWorkspace.shared.icon(forFile: urls.first?.path ?? "/")).resizable()
    case .image:
      if let thumbnail {
        Image(nsImage: thumbnail).resizable().scaledToFill()
          .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
      } else {
        Image(systemName: "photo").font(.caption2).foregroundStyle(.secondary)
      }
    case .color(let red, let green, let blue, let alpha):
      RoundedRectangle(cornerRadius: 4, style: .continuous)
        .fill(Color(red: red, green: green, blue: blue, opacity: alpha))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.white.opacity(0.3)))
    }
  }
}
