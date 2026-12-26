// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// A web page kept in the dock: DockFix's website item. DockFix can show the site's
/// favicon, fetched from the network; Tsukumo stays offline, so the tile always uses
/// DockFix's "monogram" look: the site's first letter on a plate coloured by its host.
enum DockLink {
  /// The page's address when it is a web page (http or https, with a host). A bare
  /// "example.com" (or "localhost:8080") gets https://, as DockFix does with a typed
  /// address; "mailto:" and other schemes are no web page.
  static func webURL(_ text: String) -> URL? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    if !text.contains("://"), let colon = text.firstIndex(of: ":") {
      let scheme = text[..<colon]
      let rest = text[text.index(after: colon)...]
      if !scheme.isEmpty, scheme.allSatisfy(\.isLetter), rest.first?.isNumber != true { return nil }
    }
    let full = text.contains("://") ? text : "https://" + text
    guard let url = URL(string: full), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
      let host = url.host, !host.isEmpty
    else { return nil }
    return url
  }

  /// The host without "www.": the tile's name when the page comes without a title.
  static func host(of address: String) -> String {
    guard let host = webURL(address)?.host?.lowercased() else { return address }
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
  }

  /// The letter on the tile: the host's first letter or digit, in capitals.
  static func monogram(for address: String) -> String {
    host(of: address).first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "?"
  }

  /// The plate's hue, from the host: the same site gets the same colour on every
  /// launch (FNV-1a, since Swift's own hashing changes from one run to the next).
  static func hue(for address: String) -> Double {
    var hash: UInt32 = 2_166_136_261
    for byte in host(of: address).utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
    return Double(hash % 360) / 360
  }

  /// The apps that open web pages, by name, each once (several copies of one browser
  /// show as one), for "Open In".
  static func browsers() -> [Browser] {
    guard let probe = URL(string: "https://example.com") else { return [] }
    var seen: Set<String> = []
    return NSWorkspace.shared.urlsForApplications(toOpen: probe)
      .compactMap { url -> Browser? in
        guard let bundleID = Bundle(url: url)?.bundleIdentifier, seen.insert(bundleID).inserted else { return nil }
        let name = FileManager.default.displayName(atPath: url.path)
        return Browser(bundleID: bundleID, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name, url: url)
      }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  struct Browser {
    let bundleID: String
    let name: String
    let url: URL

    /// The app's icon, menu-sized.
    var icon: NSImage {
      let icon = NSWorkspace.shared.icon(forFile: url.path)
      icon.size = NSSize(width: 16, height: 16)
      return icon
    }
  }

  /// DockFix's website "browser", when it names an app: its bundle identifier.
  static func browser(fromDockFix value: Any?) -> String? {
    guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), text.contains("."),
      !text.contains(" "), !text.contains("/")
    else { return nil }
    return text
  }

  /// The item a web address dropped on the dock becomes, named by its host.
  static func item(for url: URL) -> DockItem {
    .link(url: url.absoluteString, title: host(of: url.absoluteString))
  }

  /// The tile's picture: the monogram on its plate, with a small globe in the corner
  /// so a site does not pass for an app.
  static func image(address: String, pixels: CGFloat, corner: Double? = nil) -> CGImage? {
    guard let canvas = IconCanvas(pixels: pixels, corner: corner) else { return nil }
    let side = canvas.side
    let hue = hue(for: address)
    let dim = dimming(hue: hue)
    canvas.fillBody(NSColor(calibratedHue: hue, saturation: 0.5, brightness: 0.82 * dim, alpha: 1).cgColor)
    let context = canvas.context
    context.saveGState()
    context.addPath(canvas.bodyPath)
    context.clip()
    let shade = NSColor(calibratedHue: hue, saturation: 0.62, brightness: 0.6 * dim, alpha: 1).cgColor
    let light = NSColor(calibratedHue: hue, saturation: 0.4, brightness: 0.92 * dim, alpha: 1).cgColor
    if let gradient = CGGradient(colorsSpace: nil, colors: [light, shade] as CFArray, locations: [0, 1]) {
      let body = canvas.body
      context.drawLinearGradient(
        gradient, start: CGPoint(x: body.midX, y: body.maxY), end: CGPoint(x: body.midX, y: body.minY), options: [])
    }
    context.restoreGState()
    let white = CGColor(gray: 1, alpha: 1)
    canvas.draw(
      monogram(for: address), size: side * 0.4, weight: .semibold, color: white,
      center: CGPoint(x: side / 2, y: side * 0.52))
    drawGlobe(on: canvas)
    return context.makeImage()
  }

  /// Yellows and greens are bright at the same brightness: they are darkened so the
  /// white letter reads on every plate.
  static func dimming(hue: Double) -> Double {
    let color = NSColor(calibratedHue: hue, saturation: 0.5, brightness: 0.82, alpha: 1)
    guard let rgb = color.usingColorSpace(.sRGB) else { return 1 }
    let luminance = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
    return luminance > 0.6 ? 0.6 / luminance : 1
  }

  private static func drawGlobe(on canvas: IconCanvas) {
    let side = canvas.side
    let size = side * 0.17
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
      .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(white: 1, alpha: 0.85)]))
    guard let globe = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)?.withSymbolConfiguration(config)
    else { return }
    let body = canvas.body
    let rect = CGRect(
      x: body.maxX - side * 0.06 - globe.size.width, y: body.minY + side * 0.06, width: globe.size.width,
      height: globe.size.height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas.context, flipped: false)
    globe.draw(in: rect)
    NSGraphicsContext.restoreGraphicsState()
  }
}

extension DockItem {
  var linkURL: String? {
    if case .link(let url, _) = self { return url }
    return nil
  }
}

extension DockTile {
  var linkURL: String? {
    if case .link(let url) = kind { return url }
    return nil
  }
}

// MARK: Opening, the menu, adding by hand

extension DockModule {
  /// Opens the page in its chosen browser, or in the default one (also when the
  /// chosen one is not installed any more).
  func openLink(_ address: String) {
    guard let url = DockLink.webURL(address) else { return }
    if let browser = preferences.linkBrowsers[address],
      let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser)
    {
      NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    } else {
      NSWorkspace.shared.open(url)
    }
  }

  /// "Open In": the default browser, then every app that opens web pages, the chosen
  /// one ticked.
  private func browserMenu(for address: String) -> NSMenuItem {
    let submenu = NSMenu()
    let chosen = preferences.linkBrowsers[address]
    let automatic = DockMenuItem("Default Browser") { [weak self] in self?.setBrowser(nil, for: address) }
    automatic.state = chosen == nil ? .on : .off
    submenu.addItem(automatic)
    submenu.addItem(.separator())
    for browser in DockLink.browsers() {
      let item = DockMenuItem(browser.name) { [weak self] in self?.setBrowser(browser.bundleID, for: address) }
      item.state = chosen == browser.bundleID ? .on : .off
      item.image = browser.icon
      submenu.addItem(item)
    }
    let parent = NSMenuItem(title: "Open In", action: nil, keyEquivalent: "")
    parent.submenu = submenu
    return parent
  }

  func setBrowser(_ bundleID: String?, for address: String) {
    var new = preferences
    new.linkBrowsers[address] = bundleID
    apply(new)
  }

  func linkMenu(url address: String) -> NSMenu {
    let menu = NSMenu()
    menu.addItem(DockMenuItem("Open") { [weak self] in self?.openLink(address) })
    menu.addItem(browserMenu(for: address))
    menu.addItem(
      DockMenuItem("Copy Link") {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(address, forType: .string)
      })
    menu.addItem(.separator())
    menu.addItem(
      DockMenuItem("Remove from Dock") { [weak self] in self?.removeLink(address) })
    return menu
  }

  func removeLink(_ address: String) {
    changeItems(DockItems.normalized(items.filter { $0.linkURL != address }))
    if preferences.linkBrowsers[address] != nil { setBrowser(nil, for: address) }
  }

  /// "Add Website" in Settings: the page joins the dock just before the Trash's
  /// group, once. Returns false for an address that is not a web page.
  @discardableResult
  func addLink(_ text: String, title: String = "") -> Bool {
    guard let url = DockLink.webURL(text) else { return false }
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let item = DockItem.link(url: url.absoluteString, title: title.isEmpty ? DockLink.host(of: text) : title)
    changeItems(DockItems.addingLink(item, to: items))
    return true
  }
}

extension DockItems {
  /// A new website joins the dock once (by address), just before the Trash's group.
  static func addingLink(_ link: DockItem, to items: [DockItem]) -> [DockItem] {
    guard let url = link.linkURL, !items.contains(where: { $0.linkURL == url }) else { return items }
    var items = items
    var index = items.firstIndex(of: .trash) ?? items.endIndex
    if index > 0, items[index - 1] == .divider { index -= 1 }
    items.insert(link, at: index)
    return normalized(items)
  }
}
