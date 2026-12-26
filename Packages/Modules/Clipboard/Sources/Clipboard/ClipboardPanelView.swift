// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI

/// The Clipboard tab of Tsukumo's panel: the latest copies (a click copies one
/// again; links with trackers can be copied clean), a search field and kind filters
/// as NotchNook's, and the link and clearing options.
struct ClipboardPanelView: View {
  let module: ClipboardModule
  let history: ClipboardHistory
  let options: ClipboardOptions
  /// How many copies the tab lists; the widget and Settings show the rest.
  static let shown = 8
  @State private var copied: UUID?
  @State private var query = ""
  @State private var kind: ClipboardEntry.Kind?
  @Environment(\.closePanel) private var closePanel
  /// Long enough to see the checkmark before the panel goes.
  static let closeDelay: Duration = .milliseconds(350)

  var body: some View {
    VStack(alignment: .leading, spacing: PanelMetrics.padding) {
      if history.access == .allowed {
        recentSection
      } else {
        PanelRows {
          PanelButtonRow(
            symbol: "hand.raised", title: Text("Allow Tsukumo to read copies"),
            caption: Text("macOS asks before Tsukumo reads what other apps copy."), tint: .orange,
            action: module.requestAccess)
        }
      }
      optionsSection
    }
  }

  private var recentSection: some View {
    VStack(alignment: .leading, spacing: 6) {
      PanelSectionTitle(Text("Recent")) {
        if !history.entries.isEmpty {
          Button("Clear") { history.clear() }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
        }
      }
      .padding(.horizontal, 2)
      PanelRows {
        if history.entries.isEmpty {
          PanelRow(
            symbol: "doc.on.clipboard", title: Text("Nothing copied yet"),
            caption: Text("Copy something: it shows up here."), tint: .secondary)
        } else {
          ClipboardSearchField(
            query: $query, kind: $kind, kinds: history.kinds, focusesOnAppear: options.searchesOnOpen
          ) {
            // Return copies the newest match.
            if let first = found.first { copy(first) }
          }
          if found.isEmpty {
            PanelRow(symbol: "magnifyingglass", title: Text("No copies match"), tint: .secondary)
          }
        }
        ForEach(found.prefix(Self.shown)) { entry in
          EntryRow(
            entry: entry, thumbnail: history.thumbnail(for: entry), isCopied: copied == entry.id,
            copy: { copy(entry) }, copyClean: { copyClean(entry) })
        }
      }
    }
  }

  /// The copies that match the search and the kind chosen.
  private var found: [ClipboardEntry] {
    history.entries(matching: query, kind: kind)
  }

  private var optionsSection: some View {
    VStack(alignment: .leading, spacing: 6) {
      PanelSectionTitle(Text("Options")).padding(.horizontal, 2)
      PanelRows {
        PanelToggleRow(
          symbol: "link", title: Text("Clean copied links"),
          caption: Text("Removes trackers such as utm_source and fbclid."), tint: .teal,
          isOn: Binding(get: { options.cleansLinks }, set: { options.cleansLinks = $0 }))
        PanelToggleRow(
          symbol: "rectangle.portrait.and.arrow.right", title: Text("Close after copying"),
          caption: Text("The panel goes once a copy is picked, ready to paste."), tint: .teal,
          isOn: Binding(get: { options.closesAfterCopy }, set: { options.closesAfterCopy = $0 }))
        PanelRow(symbol: "timer", title: Text("Clear the clipboard"), tint: .teal) {
          Picker(selection: Binding(get: { options.clearDelay }, set: { options.clearDelay = $0 })) {
            ForEach(ClipboardOptions.ClearDelay.allCases, id: \.self) { Text($0.title).tag($0) }
          } label: {
            Text("Clear the clipboard")
          }
          .labelsHidden()
          .fixedSize()
        }
      }
    }
  }

  private func copy(_ entry: ClipboardEntry) {
    module.copy(entry)
    flash(entry.id)
    closeIfChosen()
  }

  private func copyClean(_ entry: ClipboardEntry) {
    guard let id = module.copyClean(entry) else { return }
    flash(id)
    closeIfChosen()
  }

  private func closeIfChosen() {
    guard options.closesAfterCopy, let closePanel else { return }
    Task {
      try? await Task.sleep(for: Self.closeDelay)
      closePanel()
    }
  }

  private func flash(_ id: UUID) {
    withAnimation(.snappy) { copied = id }
    Task {
      try? await Task.sleep(for: .seconds(1.2))
      if copied == id { withAnimation(.snappy) { copied = nil } }
    }
  }
}

/// One copy in the panel's row metrics, with its kind and age underneath.
private struct EntryRow: View {
  let entry: ClipboardEntry
  let thumbnail: NSImage?
  let isCopied: Bool
  let copy: () -> Void
  let copyClean: () -> Void
  @State private var hovering = false

  var body: some View {
    HStack(spacing: PanelMetrics.iconSpacing) {
      Button(action: copy) {
        HStack(spacing: PanelMetrics.iconSpacing) {
          ClipboardEntryIcon(entry: entry, thumbnail: thumbnail)
            .frame(width: 18, height: 18)
            .overlay(alignment: .bottomTrailing) { sourceBadge }
            .frame(width: PanelMetrics.iconWidth)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: entry.preview).font(.system(size: 12, weight: .semibold)).lineLimit(1)
              .truncationMode(.middle)
            caption.font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help(Text("Copy"))
      .onDrag { ClipboardWidget.provider(for: entry) }
      trailing
    }
    .padding(.horizontal, PanelMetrics.rowHorizontalInset)
    .padding(.vertical, PanelMetrics.rowVerticalInset)
    .background(
      RoundedRectangle(cornerRadius: 7, style: .continuous)
        .fill(Color.primary.opacity(isCopied ? 0.1 : hovering ? 0.06 : 0))
        .padding(3)
    )
    .onHover { hovering = $0 }
  }

  @ViewBuilder private var trailing: some View {
    if isCopied {
      Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.green)
    } else if !trackers.isEmpty {
      Button(action: copyClean) {
        Image(systemName: "wand.and.sparkles").font(.system(size: 12, weight: .semibold)).foregroundStyle(.teal)
      }
      .buttonStyle(.plain)
      .help(Text("Copy without \(trackers.joined(separator: ", "))"))
      .accessibilityLabel(Text("Copy without trackers"))
    }
  }

  private var trackers: [String] {
    guard case .link(let url) = entry.content else { return [] }
    return URLCleaner.clean(url.absoluteString)?.removed ?? []
  }

  /// The icon of the app the copy came from, over the corner of its kind.
  @ViewBuilder private var sourceBadge: some View {
    if let app = entry.sourceApp, let icon = ClipboardApps.icon(of: app) {
      Image(nsImage: icon)
        .resizable()
        .frame(width: 11, height: 11)
        .offset(x: 4, y: 4)
        .accessibilityHidden(true)
    }
  }

  /// Kind and age, then the app the copy came from.
  private var caption: Text {
    guard let app = entry.sourceApp else { return kindAndAge }
    return kindAndAge + Text(verbatim: " · \(ClipboardApps.name(of: app))")
  }

  private var kindAndAge: Text {
    let age = entry.date.formatted(.relative(presentation: .named))
    switch entry.content {
    case .text: return Text("Text · \(age)")
    case .link:
      let count = trackers.count
      return count == 0 ? Text("Link · \(age)") : Text("Link with ^[\(count) tracker](inflect: true) · \(age)")
    case .files(let urls): return Text("^[\(urls.count) file](inflect: true) · \(age)")
    case .image: return Text("Image · \(age)")
    case .color: return Text("Color · \(age)")
    }
  }
}
