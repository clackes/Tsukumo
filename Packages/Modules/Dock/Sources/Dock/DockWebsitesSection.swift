// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI

/// Settings → Dock → Websites (DockFix's website items): the pages kept in the dock,
/// each with a button that removes it, and a field that adds one.
struct DockWebsitesSection: View {
  let module: DockModule
  @State private var links: [(url: String, title: String)] = []
  @State private var address = ""
  @State private var title = ""

  var body: some View {
    Section {
      ForEach(links, id: \.url) { link in
        LabeledContent {
          Button("Remove") { module.removeLink(link.url) }
        } label: {
          HStack(spacing: TsukumoTokens.Spacing.sm) {
            if let icon = DockLink.image(address: link.url, pixels: 40) {
              Image(decorative: icon, scale: 2)
                .resizable()
                .frame(width: 20, height: 20)
            }
            VStack(alignment: .leading) {
              Text(verbatim: link.title)
              Text(verbatim: link.url)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            }
          }
        }
      }
      TextField("Address", text: $address, prompt: Text(verbatim: "example.com"))
        .onSubmit(add)
      TextField("Name", text: $title, prompt: Text("The site's name"))
        .onSubmit(add)
      Button("Add Website", action: add)
        .disabled(DockLink.webURL(address) == nil)
    } header: {
      Text("Websites")
    } footer: {
      Text(
        """
        A website opens in your browser with a click. Its tile shows the site's first letter: \
        Tsukumo never goes online to fetch the site's icon. A web address dragged from a \
        browser onto the dock is added too.
        """)
    }
    .onAppear(perform: reload)
    .onReceive(NotificationCenter.default.publisher(for: DockModule.preferencesChanged)) { _ in reload() }
  }

  private func add() {
    guard module.addLink(address, title: title) else { return }
    address = ""
    title = ""
  }

  private func reload() {
    links = module.items.compactMap { item in
      if case .link(let url, let title) = item { return (url, title) }
      return nil
    }
  }

}
