// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DiskArbitration

/// A disk image the user opened, mounted as a volume.
struct DiskImage: Equatable, Sendable {
  /// Where it is mounted.
  let path: String
  let name: String
}

/// DockFix's "Show open disk images": the mounted disk images, found through Disk
/// Arbitration. A disk image's device model is "Disk Image" (checked on 23 Dec 2026
/// with HFS+ and APFS images: both, and their whole disks, say so).
enum DiskImages {
  static func isDiskImage(model: String?) -> Bool {
    model?.trimmingCharacters(in: .whitespaces) == "Disk Image"
  }

  /// The disk images mounted now, by name. Hidden volumes are left out.
  static func mounted() -> [DiskImage] {
    guard let session = DASessionCreate(kCFAllocatorDefault) else { return [] }
    let volumes =
      FileManager.default.mountedVolumeURLs(
        includingResourceValuesForKeys: [.volumeLocalizedNameKey], options: [.skipHiddenVolumes]) ?? []
    return volumes.compactMap { url -> DiskImage? in
      guard let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL),
        let description = DADiskCopyDescription(disk) as? [String: Any],
        isDiskImage(model: description[kDADiskDescriptionDeviceModelKey as String] as? String)
      else { return nil }
      let name = (try? url.resourceValues(forKeys: [.volumeLocalizedNameKey]))?.volumeLocalizedName
      return DiskImage(path: url.path, name: name ?? url.lastPathComponent)
    }
    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
}

// MARK: Disk images beside the Trash

extension DockModule {
  /// Follows volumes coming and going while disk images are shown.
  func startDiskImages() {
    let workspace = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification,
    ] {
      context.resources.addObserver(name, center: workspace) { [weak self] in self?.refreshDiskImages() }
    }
    refreshDiskImages()
  }

  /// Reads the mounted disk images again; none while they are not shown.
  func refreshDiskImages() {
    let images = preferences.showsDiskImages ? DiskImages.mounted() : []
    guard images != diskImages else { return }
    diskImages = images
    refresh()
  }

  /// Unmounts the disk image and ejects it, off the main thread.
  func ejectDiskImage(path: String) {
    let url = URL(fileURLWithPath: path)
    FileManager.default.unmountVolume(at: url, options: [.allPartitionsAndEjectDisk], completionHandler: { _ in })
  }

  func diskImageMenu(path: String) -> NSMenu {
    let menu = NSMenu()
    menu.addItem(DockMenuItem("Open") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) })
    menu.addItem(DockMenuItem("Eject") { [weak self] in self?.ejectDiskImage(path: path) })
    return menu
  }
}
