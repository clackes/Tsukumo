// SPDX-FileCopyrightText: 2026 Tsukumo contributors
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import CoreText

/// Icons Tsukumo draws itself (phase 4). Apple's Dock shows Calendar's date and
/// Clock's time with plug-ins it loads into its own process; Tsukumo draws its own
/// versions, changed by one timer to the next minute (or the next day), and only while
/// one of these apps is in the dock.
enum LiveIcons {
  static let calendarApp = "com.apple.iCal"
  static let clockApp = "com.apple.clock"

  static func isLive(_ bundleID: String) -> Bool { bundleID == calendarApp || bundleID == clockApp }

  /// What the picture depends on: the day for Calendar, the minute for Clock.
  static func stamp(bundleID: String, date: Date, calendar: Calendar = .current) -> String {
    let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    let day = "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    return bundleID == clockApp ? day + " \(parts.hour ?? 0):\(parts.minute ?? 0)" : day
  }

  /// When the next picture is due: the next minute with Clock in the dock, else the
  /// next midnight with Calendar; nil with neither.
  static func nextChange(after date: Date, bundleIDs: Set<String>, calendar: Calendar = .current) -> Date? {
    if bundleIDs.contains(clockApp) {
      return calendar.nextDate(after: date, matching: DateComponents(second: 0), matchingPolicy: .nextTime)
    }
    guard bundleIDs.contains(calendarApp) else { return nil }
    return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))
  }

  static func image(
    bundleID: String, pixels: CGFloat, date: Date, calendar: Calendar = .current, locale: Locale = .current
  ) -> CGImage? {
    guard let canvas = IconCanvas(pixels: pixels) else { return nil }
    if bundleID == clockApp {
      drawClock(on: canvas, date: date, calendar: calendar)
    } else {
      drawCalendar(on: canvas, date: date, calendar: calendar, locale: locale)
    }
    return canvas.context.makeImage()
  }

  /// A dark tile with the month on a red band above the day of the month, in the
  /// colours of Calendar's own icon since macOS 26.
  private static func drawCalendar(on canvas: IconCanvas, date: Date, calendar: Calendar, locale: Locale) {
    let body = canvas.body
    let context = canvas.context
    canvas.fillBody(CGColor(gray: 0.11, alpha: 1))
    let band = CGRect(x: body.minX, y: body.maxY - body.height * 0.27, width: body.width, height: body.height * 0.27)
    context.saveGState()
    context.addPath(canvas.bodyPath)
    context.clip()
    context.setFillColor(CGColor(srgbRed: 0.98, green: 0.32, blue: 0.33, alpha: 1))
    context.fill(band)
    context.restoreGState()
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.locale = locale
    formatter.timeZone = calendar.timeZone
    formatter.setLocalizedDateFormatFromTemplate("MMM")
    let month = formatter.string(from: date).replacingOccurrences(of: ".", with: "").uppercased(with: locale)
    let white = CGColor(gray: 1, alpha: 1)
    canvas.draw(
      month, size: body.height * 0.15, weight: .semibold, color: white, center: CGPoint(x: body.midX, y: band.midY))
    canvas.draw(
      String(calendar.component(.day, from: date)), size: body.height * 0.46, weight: .regular, color: white,
      center: CGPoint(x: body.midX, y: body.minY + (band.minY - body.minY) / 2))
  }

  /// A black face with white marks and hands and an orange centre, in the colours of
  /// Clock's own icon. No second hand: the picture changes once a minute.
  private static func drawClock(on canvas: IconCanvas, date: Date, calendar: Calendar) {
    let body = canvas.body
    let context = canvas.context
    canvas.fillBody(CGColor(gray: 0.05, alpha: 1))
    let center = CGPoint(x: body.midX, y: body.midY)
    let radius = body.width * 0.46
    context.setLineCap(.round)
    for mark in 0..<60 {
      let angle = Double(mark) / 60 * 2 * .pi
      let isHour = mark % 5 == 0
      context.setStrokeColor(CGColor(gray: isHour ? 1 : 0.55, alpha: 1))
      context.setLineWidth(radius * (isHour ? 0.045 : 0.015))
      context.move(to: point(center, angle: angle, length: radius * (isHour ? 0.78 : 0.86)))
      context.addLine(to: point(center, angle: angle, length: radius * 0.92))
      context.strokePath()
    }
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    let minutes = Double(parts.minute ?? 0)
    let hours = Double((parts.hour ?? 0) % 12) + minutes / 60
    context.setStrokeColor(CGColor(gray: 1, alpha: 1))
    for (turn, length, width) in [(hours / 12, 0.5, 0.075), (minutes / 60, 0.74, 0.05)] {
      context.setLineWidth(radius * width)
      context.move(to: center)
      context.addLine(to: point(center, angle: turn * 2 * .pi, length: radius * length))
      context.strokePath()
    }
    let dot = radius * 0.07
    context.setFillColor(CGColor(srgbRed: 1, green: 0.58, blue: 0, alpha: 1))
    context.fillEllipse(in: CGRect(x: center.x - dot, y: center.y - dot, width: dot * 2, height: dot * 2))
  }

  /// Clockwise from twelve o'clock, y up.
  private static func point(_ center: CGPoint, angle: Double, length: Double) -> CGPoint {
    CGPoint(x: center.x + sin(angle) * length, y: center.y + cos(angle) * length)
  }
}

/// A minimised window's tile (phase 4): a small window with its app's icon in the
/// corner, as Apple's Dock badges a window's picture. The picture of the window itself
/// would need Screen Recording; that comes with the previews of phase 5.
enum MinimizedIcon {
  static func image(appIcon: CGImage?, pixels: CGFloat) -> CGImage? {
    guard let canvas = IconCanvas(pixels: pixels) else { return nil }
    let context = canvas.context
    let side = canvas.side
    let window = CGRect(x: side * 0.1, y: side * 0.2, width: side * 0.8, height: side * 0.62)
    let corner = side * 0.06
    context.saveGState()
    context.setShadow(
      offset: CGSize(width: 0, height: -side * 0.01), blur: side * 0.03, color: CGColor(gray: 0, alpha: 0.35))
    context.addPath(CGPath(roundedRect: window, cornerWidth: corner, cornerHeight: corner, transform: nil))
    context.setFillColor(CGColor(gray: 0.96, alpha: 1))
    context.fillPath()
    context.restoreGState()
    let bar = CGRect(x: window.minX, y: window.maxY - side * 0.11, width: window.width, height: side * 0.11)
    context.saveGState()
    context.addPath(CGPath(roundedRect: window, cornerWidth: corner, cornerHeight: corner, transform: nil))
    context.clip()
    context.setFillColor(CGColor(gray: 0.84, alpha: 1))
    context.fill(bar)
    context.restoreGState()
    let colors = [(1.0, 0.37, 0.34), (1.0, 0.74, 0.18), (0.16, 0.79, 0.25)]
    for (index, color) in colors.enumerated() {
      let dot = side * 0.035
      let centerX = window.minX + side * 0.06 + CGFloat(index) * side * 0.07
      context.setFillColor(CGColor(srgbRed: color.0, green: color.1, blue: color.2, alpha: 1))
      context.fillEllipse(in: CGRect(x: centerX - dot, y: bar.midY - dot, width: dot * 2, height: dot * 2))
    }
    if let appIcon {
      context.draw(appIcon, in: CGRect(x: side * 0.5, y: side * 0.02, width: side * 0.48, height: side * 0.48))
    }
    return context.makeImage()
  }
}

/// Icons cut to the shape chosen in Settings → Dock → Looks (phase 5).
enum IconShapes {
  /// The icon cut to a circle as wide as the icon grid's body (824/1024), so the
  /// rounded square's corners go and the shadow below it with them.
  static func cut(_ image: CGImage?, to shape: DockIconShape) -> CGImage? {
    guard shape == .circle, let image, let canvas = IconCanvas(pixels: CGFloat(max(image.width, image.height)))
    else { return image }
    let full = CGRect(x: 0, y: 0, width: canvas.side, height: canvas.side)
    canvas.context.addEllipse(in: canvas.body)
    canvas.context.clip()
    canvas.context.interpolationQuality = .high
    canvas.context.draw(image, in: full)
    return canvas.context.makeImage()
  }

  /// The icon in grey, each pixel at its own lightness, its transparency kept: drawn,
  /// then a grey laid over it in the saturation blend mode, then cut to the icon's
  /// own alpha again.
  static func grayscale(_ image: CGImage) -> CGImage? {
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard
      let context = CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    context.draw(image, in: rect)
    context.setBlendMode(.saturation)
    context.setFillColor(CGColor(gray: 0.5, alpha: 1))
    context.fill(rect)
    context.setBlendMode(.destinationIn)
    context.draw(image, in: rect)
    return context.makeImage()
  }
}

/// A square bitmap with the macOS icon grid: the tile's body is 824/1024 of the side,
/// with corners of 185/1024.
struct IconCanvas {
  /// The body's corners as a share of the side: Apple's grid, or at most half the body.
  static let appleCorner: CGFloat = 185 / 1024
  static let roundest: CGFloat = 412 / 1024
  let context: CGContext
  let side: CGFloat
  let corner: CGFloat

  /// `corner` is a share of the side (DockFix's tile corners); nil for Apple's grid.
  init?(pixels: CGFloat, corner: Double? = nil) {
    let size = Int(pixels.rounded(.up))
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard size > 0,
      let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    self.context = context
    side = CGFloat(size)
    self.corner = corner.map { min(max(CGFloat($0), 0), Self.roundest) } ?? Self.appleCorner
  }

  var body: CGRect {
    CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: side * 100 / 1024, dy: side * 100 / 1024)
  }

  /// The body's outline: a rounded square, as app icons have.
  var bodyPath: CGPath {
    let radius = side * corner
    guard radius > 0 else { return CGPath(rect: body, transform: nil) }
    return CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)
  }

  /// The body, with a soft shadow below it as app icons have.
  func fillBody(_ color: CGColor) {
    context.saveGState()
    context.setShadow(
      offset: CGSize(width: 0, height: -side * 0.012), blur: side * 0.03, color: CGColor(gray: 0, alpha: 0.3))
    context.addPath(bodyPath)
    context.setFillColor(color)
    context.fillPath()
    context.restoreGState()
  }

  /// One line of text centred on `center`, by its digits' or capitals' height.
  func draw(_ text: String, size: CGFloat, weight: NSFont.Weight, color: CGColor, center: CGPoint) {
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    let attributes: [NSAttributedString.Key: Any] = [
      .font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
    context.textPosition = CGPoint(x: center.x - bounds.width / 2 - bounds.minX, y: center.y - font.capHeight / 2)
    CTLineDraw(line, context)
  }
}
