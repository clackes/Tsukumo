// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import DesignSystem
import SwiftUI

/// The picture of the Image mark (DockFix's), read once per file and kept small: a mark
/// is at most 24 pt.
struct DockMarkPicture {
  static let pixels: CGFloat = 96
  private var path: String?
  private var image: CGImage?

  /// The picture at `path`; nil without one, or when the file is gone or not an image.
  mutating func picture(at path: String?) -> CGImage? {
    if path != self.path {
      self.path = path
      image = path.flatMap(Self.load)
    }
    return image
  }

  private static func load(_ path: String) -> CGImage? {
    guard let file = NSImage(contentsOfFile: path), file.size.width > 0, file.size.height > 0 else { return nil }
    let ratio = pixels / max(file.size.width, file.size.height)
    var rect = CGRect(x: 0, y: 0, width: file.size.width * ratio, height: file.size.height * ratio)
    return file.cgImage(forProposedRect: &rect, context: nil, hints: nil)
  }
}

extension DockLook {
  /// The look with `other`'s mark picture: a theme brings none of its own.
  func keepingPicture(of other: DockLook) -> DockLook {
    var copy = self
    copy.markImage = other.markImage
    return copy
  }

  /// The look to share: the picture is a file on this Mac, and its path names the user.
  var withoutPicture: DockLook { keepingPicture(of: DockLook()) }
}

extension DockSettings {
  /// The copies of the user's images this dock uses: apps' icons and the mark's picture.
  var pictureFiles: Set<String> { Set(customIcons.values).union(look.markImage.map { [$0] } ?? []) }

  /// Whether a mark in use is the Image one.
  var usesMarkPicture: Bool {
    look.indicator == .image || (marksFrontApp && look.frontMark.style == .image)
      || (marksHiddenApps && look.hiddenMark.style == .image)
      || (marksMinimizedApps && look.minimizedMark.style == .image)
  }
}

/// Settings → Dock → Looks: the picture of the Image mark, the same for every app.
struct DockMarkPictureRow: View {
  let module: DockModule
  @Binding var path: String?

  var body: some View {
    LabeledContent {
      HStack(spacing: TsukumoTokens.Spacing.sm) {
        if let path, let image = NSImage(contentsOfFile: path) {
          Image(nsImage: image).resizable().scaledToFit().frame(width: 18, height: 18)
        }
        Button("Choose…") {
          if let chosen = module.pickMarkPicture() { path = chosen }
        }
        if path != nil {
          Button("Remove") { path = nil }
        }
      }
    } label: {
      Text("Mark picture")
      Text("It keeps its own colors. Without a picture the mark is a dot.")
    }
  }
}
