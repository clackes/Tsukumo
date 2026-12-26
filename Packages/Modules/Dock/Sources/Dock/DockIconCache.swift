// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// App and Trash icons, drawn once per size.
@MainActor
struct IconCache {
  private var images: [String: CGImage] = [:]
  /// Calendar's and Clock's pictures, each kept only for its current day or minute.
  private var live: [String: (stamp: String, image: CGImage?)] = [:]
  /// The shape apps' icons are cut to (phase 5).
  private(set) var shape = DockIconShape.system
  /// Apps' icons chosen by the user: bundle id to an image file.
  private(set) var customIcons: [String: String] = [:]
  /// The plates' corners as a share of the side (DockFix's tile corners); nil for Apple's.
  private(set) var plateCorner: Double?

  /// New choices from Settings. Returns the apps whose pictures change; a new shape
  /// changes every app's, which the bar redraws anyway, as new corners do the plates'.
  mutating func configure(
    shape: DockIconShape, customIcons: [String: String], plateCorner: Double? = nil
  ) -> Set<String> {
    if shape != self.shape {
      self.shape = shape
      images.removeAll()
      live.removeAll()
    }
    if plateCorner != self.plateCorner {
      self.plateCorner = plateCorner
      images = images.filter { !$0.key.hasPrefix("link:") && !$0.key.hasPrefix("appfolder:") }
    }
    let changed = Set(customIcons.keys).union(self.customIcons.keys).filter {
      customIcons[$0] != self.customIcons[$0]
    }
    self.customIcons = customIcons
    return changed
  }

  mutating func appIcon(bundleID: String, pixels: CGFloat) -> CGImage? {
    let custom = customIcons[bundleID]
    let key = "\(bundleID)@\(Int(pixels))\(custom.map { ":" + $0 } ?? "")"
    if let custom {
      if let image = images[key] { return image }
      if let file = NSImage(contentsOfFile: custom) {
        let image = IconShapes.cut(Self.render(file, pixels: pixels), to: shape)
        images[key] = image
        return image
      }
    }
    if LiveIcons.isLive(bundleID) {
      let now = Date()
      let stamp = LiveIcons.stamp(bundleID: bundleID, date: now)
      if let cached = live[key], cached.stamp == stamp { return cached.image }
      // Tsukumo speaks English; the month follows the user's language, as app names do.
      let locale = Locale(identifier: Locale.preferredLanguages.first ?? "en")
      let image = IconShapes.cut(
        LiveIcons.image(bundleID: bundleID, pixels: pixels, date: now, locale: locale), to: shape)
      live[key] = (stamp, image)
      return image
    }
    if let image = images[key] { return image }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
    let image = IconShapes.cut(Self.render(NSWorkspace.shared.icon(forFile: url.path), pixels: pixels), to: shape)
    images[key] = image
    return image
  }

  /// The app's icon, in grey when `gray` (a hidden app's, DockFix's hidden icon). The
  /// grey copy is kept like the rest, except for live icons, which change.
  mutating func appIcon(bundleID: String, pixels: CGFloat, gray: Bool) -> CGImage? {
    guard gray else { return appIcon(bundleID: bundleID, pixels: pixels) }
    let live = LiveIcons.isLive(bundleID)
    let key = "gray:\(bundleID)@\(Int(pixels)):\(customIcons[bundleID] ?? "")"
    if !live, let image = images[key] { return image }
    let image = appIcon(bundleID: bundleID, pixels: pixels).flatMap(IconShapes.grayscale)
    if !live { images[key] = image }
    return image
  }

  mutating func fileIcon(path: String, pixels: CGFloat) -> CGImage? {
    let key = "file:\(path)@\(Int(pixels))"
    if let image = images[key] { return image }
    let image = Self.render(NSWorkspace.shared.icon(forFile: path), pixels: pixels)
    images[key] = image
    return image
  }

  /// A minimised window: a small window with its app's icon in the corner.
  mutating func windowIcon(bundleID: String?, pixels: CGFloat) -> CGImage? {
    let custom = bundleID.flatMap { customIcons[$0] } ?? ""
    let key = "window:\(bundleID ?? "")@\(Int(pixels)):\(custom)"
    if let image = images[key] { return image }
    let app = bundleID.flatMap { appIcon(bundleID: $0, pixels: pixels) }
    let image = MinimizedIcon.image(appIcon: app, pixels: pixels)
    images[key] = image
    return image
  }

  /// A website's tile (`DockLink`), cut to the icon shape like apps.
  mutating func linkIcon(url: String, pixels: CGFloat) -> CGImage? {
    let key = "link:\(url)@\(Int(pixels))"
    if let image = images[key] { return image }
    let image = IconShapes.cut(DockLink.image(address: url, pixels: pixels, corner: plateCorner), to: shape)
    images[key] = image
    return image
  }

  /// An app folder's tile: its first apps' icons on a plate (`DockAppFolder`).
  mutating func appFolderIcon(apps: [String], pixels: CGFloat) -> CGImage? {
    let shown = apps.prefix(DockAppFolder.tileLimit)
    let key = "appfolder:\(shown.joined(separator: ","))@\(Int(pixels))"
    if let image = images[key] { return image }
    let icons = shown.compactMap { appIcon(bundleID: $0, pixels: (pixels / 2).rounded(.up)) }
    let image = DockAppFolder.image(icons: icons, pixels: pixels, corner: plateCorner)
    images[key] = image
    return image
  }

  /// Apple's empty or full Trash, or the picture chosen for it (the same either way).
  mutating func trashIcon(full: Bool, pixels: CGFloat) -> CGImage? {
    if let custom = customIcons[DockCustomIcons.trashKey] {
      let key = "trash:\(custom)@\(Int(pixels))"
      if let image = images[key] { return image }
      if let file = NSImage(contentsOfFile: custom) {
        let image = Self.render(file, pixels: pixels)
        images[key] = image
        return image
      }
    }
    let key = "trash.\(full)@\(Int(pixels))"
    if let image = images[key] { return image }
    guard let icon = NSImage(named: full ? NSImage.trashFullName : NSImage.trashEmptyName) else { return nil }
    let image = Self.render(icon, pixels: pixels)
    images[key] = image
    return image
  }

  private static func render(_ image: NSImage, pixels: CGFloat) -> CGImage? {
    var rect = CGRect(x: 0, y: 0, width: pixels, height: pixels)
    return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
  }
}
