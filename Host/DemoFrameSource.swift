import AppKit
import CoreMedia
import CoreVideo
import Foundation
import HelmKit

/// Draws an animated, synthetic macOS desktop and emits it as pixel buffers.
/// Used only when Helm Host is launched with `-demo`; it needs no Screen
/// Recording or Accessibility permission and exercises the real H.264 pipeline.
final class DemoFrameSource: @unchecked Sendable {
    let width = 1440
    let height = 900
    let frameRate = 15

    private let onFrame: @Sendable (CVPixelBuffer, CMTime) -> Void
    private let queue = DispatchQueue(label: "studio.helm.demo", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var pool: CVPixelBufferPool?
    private var frameNumber: Int64 = 0
    private let startDate = Date()
    private let calendar = Calendar(identifier: .gregorian)

    init(onFrame: @escaping @Sendable (CVPixelBuffer, CMTime) -> Void) {
        self.onFrame = onFrame
    }

    func start() {
        queue.async { [weak self] in
            guard let self else { return }
            let attributes: [CFString: Any] = [
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey: self.width,
                kCVPixelBufferHeightKey: self.height,
                kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
                kCVPixelBufferCGBitmapContextCompatibilityKey: true
            ]
            CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &self.pool)

            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(Int(1000 / self.frameRate)))
            timer.setEventHandler { [weak self] in self?.tick() }
            self.timer = timer
            timer.resume()
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.timer?.cancel()
            self?.timer = nil
        }
    }

    private func tick() {
        guard let pool else { return }
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess,
              let pixelBuffer = buffer else { return }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer),
              let context = CGContext(
                data: base,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ) else { return }

        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        let graphics = NSGraphicsContext(cgContext: context, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics

        let elapsed = Date().timeIntervalSince(startDate)
        drawDesktop(elapsed: elapsed)

        NSGraphicsContext.restoreGraphicsState()

        frameNumber += 1
        let time = CMClockGetTime(CMClockGetHostTimeClock())
        onFrame(pixelBuffer, time)
    }

    // MARK: - Scene

    private func drawDesktop(elapsed: TimeInterval) {
        let amber = NSColor(calibratedRed: 1.0, green: 0.70, blue: 0.32, alpha: 1)
        let teal = NSColor(calibratedRed: 0.36, green: 0.88, blue: 0.80, alpha: 1)

        // Ocean-dusk wallpaper.
        let gradient = NSGradient(colors: [
            NSColor(calibratedRed: 0.027, green: 0.075, blue: 0.125, alpha: 1),
            NSColor(calibratedRed: 0.047, green: 0.180, blue: 0.230, alpha: 1),
            NSColor(calibratedRed: 0.075, green: 0.290, blue: 0.310, alpha: 1)
        ])
        gradient?.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)

        // Warm harbour sun + teal glow.
        drawGlow(center: CGPoint(x: 1090, y: 285), radius: 330, color: amber.withAlphaComponent(0.42))
        drawGlow(center: CGPoint(x: 230, y: 700), radius: 430, color: teal.withAlphaComponent(0.24))
        drawGlow(center: CGPoint(x: 760, y: 460 + 180 * sin(elapsed * 0.25)), radius: 280, color: NSColor.white.withAlphaComponent(0.06))

        // Slow swell lines across the lower third.
        for line in 0..<4 {
            let path = NSBezierPath()
            let baseY = CGFloat(690 + line * 42)
            let phase = elapsed * (0.35 + Double(line) * 0.07) + Double(line)
            path.move(to: CGPoint(x: 0, y: baseY))
            for x in stride(from: 0, through: width, by: 24) {
                let y = baseY + CGFloat(sin(Double(x) * 0.009 + phase) * 15)
                path.line(to: CGPoint(x: CGFloat(x), y: y))
            }
            path.line(to: CGPoint(x: width, y: height))
            path.line(to: CGPoint(x: 0, y: height))
            path.close()
            (line == 0 ? teal : NSColor.white).withAlphaComponent(0.045 + CGFloat(line) * 0.012).setFill()
            path.fill()
        }

        drawMenuBar(amber: amber, teal: teal, elapsed: elapsed)
        drawNotesWindow(elapsed: elapsed, amber: amber, teal: teal)
        drawStatusWindow(elapsed: elapsed, amber: amber, teal: teal)
        drawDock()
        drawDemoBadge()
        drawCursor(elapsed: elapsed)
    }

    private func drawGlow(center: CGPoint, radius: CGFloat, color: NSColor) {
        let colors = [color, color.withAlphaComponent(0)] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]),
              let context = NSGraphicsContext.current?.cgContext else { return }
        context.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: radius,
            options: []
        )
    }

    private func drawMenuBar(amber: NSColor, teal: NSColor, elapsed: TimeInterval) {
        let bar = NSRect(x: 0, y: 0, width: width, height: 42)
        NSColor(calibratedWhite: 0.02, alpha: 0.42).setFill()
        bar.fill()
        NSColor.white.withAlphaComponent(0.08).setFill()
        NSRect(x: 0, y: 41.5, width: CGFloat(width), height: 0.5).fill()

        drawSymbol("sailboat.fill", in: NSRect(x: 20, y: 10, width: 23, height: 23), color: amber, weight: .semibold)
        drawText("Helm Demo", at: CGPoint(x: 52, y: 10), font: .systemFont(ofSize: 15, weight: .bold), color: .white)
        let menus: [(String, CGFloat)] = [("File", 178), ("Edit", 228), ("View", 278), ("Window", 332), ("Help", 404)]
        for (title, x) in menus {
            drawText(title, at: CGPoint(x: x, y: 11), font: .systemFont(ofSize: 14, weight: .medium), color: NSColor.white.withAlphaComponent(0.88))
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEE d MMM"
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm"
        let now = Date()
        let rightText = "\(formatter.string(from: now))  \(clock.string(from: now))"
        let text = NSAttributedString(string: rightText, attributes: [
            .font: NSFont.systemFont(ofSize: 13.5, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.92)
        ])
        let size = text.size()
        text.draw(at: CGPoint(x: CGFloat(width) - size.width - 24, y: 12))

        drawSymbol("wifi", in: NSRect(x: CGFloat(width) - size.width - 62, y: 12, width: 21, height: 18), color: .white, weight: .semibold)
        drawSymbol("battery.100", in: NSRect(x: CGFloat(width) - size.width - 92, y: 11, width: 27, height: 18), color: teal, weight: .regular)
        _ = elapsed
    }

    private func drawNotesWindow(elapsed: TimeInterval, amber: NSColor, teal: NSColor) {
        let frame = NSRect(x: 138, y: 112, width: 776, height: 574)
        drawWindowChrome(frame: frame, title: "Helm — Field Notes", light: true)

        // Sidebar.
        let sidebar = NSRect(x: frame.minX, y: frame.minY + 40, width: 206, height: frame.height - 40)
        let sidebarPath = NSBezierPath(roundedRect: sidebar, xRadius: 0, yRadius: 0)
        NSGradient(colors: [
            NSColor(calibratedRed: 0.043, green: 0.145, blue: 0.205, alpha: 1),
            NSColor(calibratedRed: 0.055, green: 0.235, blue: 0.275, alpha: 1)
        ])?.draw(in: sidebarPath, angle: -90)

        drawSymbol("sailboat.fill", in: NSRect(x: 168, y: 178, width: 28, height: 28), color: amber, weight: .semibold)
        drawText("Helm Notes", at: CGPoint(x: 204, y: 180), font: .systemFont(ofSize: 19, weight: .bold), color: .white)
        drawText("DEMO WORKSPACE", at: CGPoint(x: 168, y: 218), font: .monospacedSystemFont(ofSize: 10, weight: .semibold), color: NSColor.white.withAlphaComponent(0.48))

        let items: [(String, String, Bool)] = [
            ("house.fill", "Welcome", true),
            ("checklist", "Today", false),
            ("folder.fill", "Logbook", false),
            ("terminal.fill", "Terminal", false),
            ("gearshape.fill", "Settings", false)
        ]
        for (index, item) in items.enumerated() {
            let y = 262 + CGFloat(index) * 46
            if item.2 {
                let highlight = NSBezierPath(roundedRect: NSRect(x: 156, y: y - 8, width: 170, height: 36), xRadius: 10, yRadius: 10)
                NSColor.white.withAlphaComponent(0.13).setFill()
                highlight.fill()
            }
            drawSymbol(item.0, in: NSRect(x: 170, y: y, width: 18, height: 18), color: item.2 ? amber : NSColor.white.withAlphaComponent(0.72))
            drawText(item.1, at: CGPoint(x: 200, y: y - 1), font: .systemFont(ofSize: 14.5, weight: item.2 ? .bold : .medium), color: item.2 ? .white : NSColor.white.withAlphaComponent(0.78))
        }

        let badge = NSBezierPath(roundedRect: NSRect(x: 162, y: 614, width: 156, height: 38), xRadius: 12, yRadius: 12)
        NSColor(calibratedRed: 0.36, green: 0.88, blue: 0.80, alpha: 0.14).setFill()
        badge.fill()
        drawText("●  Connected", at: CGPoint(x: 176, y: 624), font: .systemFont(ofSize: 12.5, weight: .bold), color: teal)

        // Content area.
        let contentX: CGFloat = 392
        drawText(longDateText().uppercased(), at: CGPoint(x: contentX, y: 178), font: .monospacedSystemFont(ofSize: 11.5, weight: .semibold), color: NSColor(calibratedRed: 0.58, green: 0.35, blue: 0.12, alpha: 1))
        drawText("Welcome aboard ⛵️", at: CGPoint(x: contentX, y: 204), font: .systemFont(ofSize: 38, weight: .heavy), color: NSColor(calibratedRed: 0.07, green: 0.11, blue: 0.16, alpha: 1))
        drawWrappedText(
            "This is a real demo desktop, captured on the Mac host, encoded to H.264 and sent to your iPhone or iPad over an end-to-end encrypted Helm session.",
            in: NSRect(x: contentX, y: 268, width: 468, height: 64),
            font: .systemFont(ofSize: 15.5, weight: .regular),
            color: NSColor(calibratedRed: 0.25, green: 0.29, blue: 0.33, alpha: 1),
            lineSpacing: 4
        )

        let card = NSRect(x: contentX, y: 354, width: 482, height: 236)
        let cardPath = NSBezierPath(roundedRect: card, xRadius: 20, yRadius: 20)
        NSColor.white.withAlphaComponent(0.72).setFill()
        cardPath.fill()
        NSColor(calibratedRed: 0.08, green: 0.13, blue: 0.18, alpha: 0.08).setStroke()
        cardPath.lineWidth = 1
        cardPath.stroke()

        drawText("FIRST WATCH", at: CGPoint(x: card.minX + 26, y: card.minY + 24), font: .monospacedSystemFont(ofSize: 11, weight: .bold), color: NSColor(calibratedRed: 0.55, green: 0.33, blue: 0.12, alpha: 1))

        let checks: [(String, Bool)] = [
            ("Open Helm Host on your Mac", true),
            ("Pair this iPhone or iPad", true),
            ("Tap, type and scroll — you have the helm", false)
        ]
        for (index, item) in checks.enumerated() {
            let y = card.minY + 62 + CGFloat(index) * 50
            let box = NSRect(x: card.minX + 26, y: y, width: 24, height: 24)
            let boxPath = NSBezierPath(roundedRect: box, xRadius: 7, yRadius: 7)
            if item.1 {
                NSColor(calibratedRed: 0.08, green: 0.52, blue: 0.46, alpha: 1).setFill()
                boxPath.fill()
                drawSymbol("checkmark", in: NSRect(x: box.minX + 5, y: box.minY + 5, width: 14, height: 14), color: .white, weight: .heavy)
            } else {
                NSColor(calibratedRed: 0.08, green: 0.52, blue: 0.46, alpha: 0.16).setFill()
                boxPath.fill()
                NSColor(calibratedRed: 0.08, green: 0.52, blue: 0.46, alpha: 0.75).setStroke()
                boxPath.lineWidth = 1.5
                boxPath.stroke()
                let dotInset: CGFloat = 12 + 2 * sin(CGFloat(elapsed) * 2)
                let dot = NSBezierPath(ovalIn: NSRect(x: box.minX + dotInset, y: box.minY + 9, width: 7, height: 7))
                NSColor(calibratedRed: 0.08, green: 0.52, blue: 0.46, alpha: 0.9).setFill()
                dot.fill()
            }
            drawText(item.0, at: CGPoint(x: card.minX + 64, y: y + 1), font: .systemFont(ofSize: 16, weight: item.1 ? .medium : .semibold), color: item.1 ? NSColor(calibratedWhite: 0.45, alpha: 1) : NSColor(calibratedRed: 0.07, green: 0.11, blue: 0.16, alpha: 1))
        }

        drawText("Live from the Mac host  ·  H.264  ·  ChaCha20-Poly1305", at: CGPoint(x: contentX, y: 714), font: .monospacedSystemFont(ofSize: 11, weight: .medium), color: NSColor(calibratedRed: 0.07, green: 0.18, blue: 0.22, alpha: 0.56))
    }

    private func drawStatusWindow(elapsed: TimeInterval, amber: NSColor, teal: NSColor) {
        let frame = NSRect(x: 956, y: 150, width: 344, height: 258)
        drawWindowChrome(frame: frame, title: "Session", light: false)

        drawText("STREAMING LIVE", at: CGPoint(x: frame.minX + 26, y: frame.minY + 62), font: .monospacedSystemFont(ofSize: 11, weight: .bold), color: teal)
        let pulse = CGFloat(0.55 + 0.45 * sin(elapsed * 3.2))
        let dot = NSBezierPath(ovalIn: NSRect(x: frame.minX + frame.width - 44, y: frame.minY + 63, width: 9, height: 9))
        NSColor(calibratedRed: 0.36, green: 0.88, blue: 0.80, alpha: pulse).setFill()
        dot.fill()

        let clock = DateFormatter()
        clock.dateFormat = "HH:mm"
        drawText(clock.string(from: Date()), at: CGPoint(x: frame.minX + 26, y: frame.minY + 84), font: .systemFont(ofSize: 58, weight: .heavy), color: .white)
        drawText(shortDateText(), at: CGPoint(x: frame.minX + 28, y: frame.minY + 154), font: .systemFont(ofSize: 14, weight: .medium), color: NSColor.white.withAlphaComponent(0.58))

        let rows: [(String, String)] = [("Video", "H.264 High"), ("Transport", "Encrypted TCP"), ("Port", "4356")]
        for (index, row) in rows.enumerated() {
            let y = frame.minY + 188 + CGFloat(index) * 22
            drawText(row.0, at: CGPoint(x: frame.minX + 28, y: y), font: .systemFont(ofSize: 12, weight: .medium), color: NSColor.white.withAlphaComponent(0.5))
            let value = NSAttributedString(string: row.1, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: NSColor.white.withAlphaComponent(0.88)
            ])
            value.draw(at: CGPoint(x: frame.maxX - 28 - value.size().width, y: y))
        }
        _ = amber
    }

    private func drawDock() {
        let dock = NSRect(x: 452, y: 838, width: 536, height: 50)
        let dockPath = NSBezierPath(roundedRect: dock, xRadius: 17, yRadius: 17)
        NSColor(calibratedWhite: 1, alpha: 0.16).setFill()
        dockPath.fill()
        NSColor.white.withAlphaComponent(0.22).setStroke()
        dockPath.lineWidth = 1
        dockPath.stroke()

        let icons: [(String, NSColor)] = [
            ("folder.fill", NSColor(calibratedRed: 0.20, green: 0.62, blue: 0.98, alpha: 1)),
            ("safari.fill", NSColor(calibratedRed: 0.12, green: 0.52, blue: 0.95, alpha: 1)),
            ("envelope.fill", NSColor(calibratedRed: 0.20, green: 0.72, blue: 0.92, alpha: 1)),
            ("calendar", NSColor(calibratedRed: 0.92, green: 0.25, blue: 0.24, alpha: 1)),
            ("checklist", NSColor(calibratedRed: 0.95, green: 0.66, blue: 0.24, alpha: 1)),
            ("terminal.fill", NSColor(calibratedRed: 0.10, green: 0.13, blue: 0.17, alpha: 1)),
            ("sailboat.fill", NSColor(calibratedRed: 0.08, green: 0.42, blue: 0.42, alpha: 1))
        ]
        for (index, icon) in icons.enumerated() {
            let rect = NSRect(x: dock.minX + 22 + CGFloat(index) * 70, y: dock.minY + 8, width: 34, height: 34)
            let path = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
            NSGradient(starting: icon.1.blended(withFraction: 0.22, of: .white) ?? icon.1, ending: icon.1)?.draw(in: path, angle: -90)
            drawSymbol(icon.0, in: NSRect(x: rect.minX + 7, y: rect.minY + 7, width: 20, height: 20), color: .white, weight: .semibold)
        }
        // Running indicator under Helm.
        let indicator = NSBezierPath(ovalIn: NSRect(x: dock.minX + 22 + 6 * 70 + 14, y: dock.maxY - 5, width: 5, height: 5))
        NSColor.white.withAlphaComponent(0.85).setFill()
        indicator.fill()
    }

    private func drawWindowChrome(frame: NSRect, title: String, light: Bool) {
        let shadowRect = frame.offsetBy(dx: 0, dy: 16)
        NSColor.black.withAlphaComponent(0.28).setFill()
        NSBezierPath(roundedRect: shadowRect.insetBy(dx: -8, dy: -4), xRadius: 22, yRadius: 22).fill()

        let baseColor = light ? NSColor(calibratedRed: 0.965, green: 0.95, blue: 0.92, alpha: 0.98) : NSColor(calibratedRed: 0.045, green: 0.085, blue: 0.125, alpha: 0.94)
        let path = NSBezierPath(roundedRect: frame, xRadius: 16, yRadius: 16)
        baseColor.setFill()
        path.fill()
        NSColor.white.withAlphaComponent(light ? 0.5 : 0.16).setStroke()
        path.lineWidth = 1
        path.stroke()

        let titleBar = NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: 40)
        let titleColor = light ? NSColor(calibratedWhite: 0.38, alpha: 1) : NSColor.white.withAlphaComponent(0.62)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: titleColor
        ]
        let attributed = NSAttributedString(string: title, attributes: attributes)
        let size = attributed.size()
        attributed.draw(at: CGPoint(x: titleBar.midX - size.width / 2, y: titleBar.minY + 11))

        let colors = [
            NSColor(calibratedRed: 1.0, green: 0.37, blue: 0.34, alpha: 1),
            NSColor(calibratedRed: 1.0, green: 0.74, blue: 0.22, alpha: 1),
            NSColor(calibratedRed: 0.24, green: 0.79, blue: 0.33, alpha: 1)
        ]
        for (index, color) in colors.enumerated() {
            let dot = NSBezierPath(ovalIn: NSRect(x: frame.minX + 18 + CGFloat(index) * 21, y: frame.minY + 14, width: 12, height: 12))
            color.setFill()
            dot.fill()
        }

        NSColor(calibratedWhite: light ? 0.0 : 1.0, alpha: 0.08).setFill()
        NSRect(x: frame.minX, y: frame.minY + 39.5, width: frame.width, height: 0.5).fill()
    }

    private func drawDemoBadge() {
        let text = NSAttributedString(string: "●  HELM DEMO FEED", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .bold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.66)
        ])
        text.draw(at: CGPoint(x: 28, y: 838))
    }

    private func drawCursor(elapsed: TimeInterval) {
        let x = 760 + 430 * sin(elapsed * 0.42) + 70 * sin(elapsed * 0.95)
        let y = 520 + 210 * cos(elapsed * 0.34) + 50 * sin(elapsed * 0.77)
        let path = NSBezierPath()
        path.move(to: CGPoint(x: x, y: y))
        path.line(to: CGPoint(x: x + 2, y: y + 26))
        path.line(to: CGPoint(x: x + 8.5, y: y + 20))
        path.line(to: CGPoint(x: x + 14, y: y + 30))
        path.line(to: CGPoint(x: x + 18.5, y: y + 27.5))
        path.line(to: CGPoint(x: x + 13, y: y + 17.5))
        path.line(to: CGPoint(x: x + 21, y: y + 17))
        path.close()

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = CGSize(width: 1, height: -2)
        shadow.shadowBlurRadius = 4
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
        shadow.set()
        NSColor.white.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.9).setStroke()
        path.lineWidth = 1.6
        path.stroke()
    }

    private func longDateText() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE, d MMMM"
        return formatter.string(from: Date())
    }

    private func shortDateText() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE · d MMMM"
        return formatter.string(from: Date())
    }

    // MARK: - Text helpers

    private func drawText(_ string: String, at point: CGPoint, font: NSFont, color: NSColor) {
        let attributed = NSAttributedString(string: string, attributes: [
            .font: font,
            .foregroundColor: color
        ])
        attributed.draw(at: point)
    }

    private func drawWrappedText(_ string: String, in rect: NSRect, font: NSFont, color: NSColor, lineSpacing: CGFloat) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        let attributed = NSAttributedString(string: string, attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ])
        attributed.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    }

    private func drawSymbol(_ name: String, in rect: NSRect, color: NSColor, weight: NSFont.Weight = .regular) {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return }
        let configuration = NSImage.SymbolConfiguration(pointSize: rect.height * 0.9, weight: weight)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        let image = base.withSymbolConfiguration(configuration) ?? base
        let size = image.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(rect.width / size.width, rect.height / size.height)
        let drawSize = CGSize(width: size.width * scale, height: size.height * scale)
        let drawRect = CGRect(
            x: rect.midX - drawSize.width / 2,
            y: rect.midY - drawSize.height / 2,
            width: drawSize.width,
            height: drawSize.height
        )
        image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
