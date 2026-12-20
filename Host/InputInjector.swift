import CoreGraphics
import Foundation
import HelmKit

/// Translates normalized Helm input events into macOS Quartz events.
final class InputInjector: @unchecked Sendable {
    private let region: CGRect
    private let source = CGEventSource(stateID: .hidSystemState)
    private let lock = NSLock()
    private var scrollRemainderX: Double = 0
    private var scrollRemainderY: Double = 0

    /// `region` is the display's bounds in global Quartz coordinates (points, top-left origin).
    init(region: CGRect) {
        self.region = region
    }

    convenience init(displayID: CGDirectDisplayID) {
        self.init(region: CGDisplayBounds(displayID))
    }

    func handle(_ event: InputEvent) {
        lock.lock()
        defer { lock.unlock() }
        switch event {
        case .mouseMove(let x, let y, let modifiers):
            postMouse(.mouseMoved, at: point(x, y), button: .left, flags: flags(modifiers))
        case .mouseDown(let x, let y, let button, let modifiers):
            let location = point(x, y)
            postMouse(.mouseMoved, at: location, button: .left, flags: [])
            postMouse(button == .left ? .leftMouseDown : .rightMouseDown, at: location, button: button, flags: flags(modifiers))
        case .mouseDrag(let x, let y, let button, let modifiers):
            postMouse(button == .left ? .leftMouseDragged : .rightMouseDragged, at: point(x, y), button: button, flags: flags(modifiers))
        case .mouseUp(let x, let y, let button, let modifiers):
            postMouse(button == .left ? .leftMouseUp : .rightMouseUp, at: point(x, y), button: button, flags: flags(modifiers))
        case .click(let x, let y, let button, let count, let modifiers):
            let location = point(x, y)
            let eventFlags = flags(modifiers)
            postMouse(.mouseMoved, at: location, button: .left, flags: [])
            let down: CGEventType = button == .left ? .leftMouseDown : .rightMouseDown
            let up: CGEventType = button == .left ? .leftMouseUp : .rightMouseUp
            postMouse(down, at: location, button: button, flags: eventFlags, clickCount: count)
            usleep(12_000)
            postMouse(up, at: location, button: button, flags: eventFlags, clickCount: count)
        case .scroll(let x, let y, let dx, let dy, let modifiers):
            let location = point(x, y)
            postMouse(.mouseMoved, at: location, button: .left, flags: [])
            scrollRemainderX += dx
            scrollRemainderY += dy
            let stepX = Int32(clamping: Int(scrollRemainderX.rounded(.towardZero)))
            let stepY = Int32(clamping: Int(scrollRemainderY.rounded(.towardZero)))
            scrollRemainderX -= Double(stepX)
            scrollRemainderY -= Double(stepY)
            guard stepX != 0 || stepY != 0 else { return }
            if let scroll = CGEvent(
                scrollWheelEvent2Source: source,
                units: .pixel,
                wheelCount: 2,
                wheel1: stepY,
                wheel2: stepX,
                wheel3: 0
            ) {
                scroll.flags = flags(modifiers)
                scroll.post(tap: .cghidEventTap)
            }
        case .key(let code, let modifiers):
            postKey(code: code, flags: flags(modifiers))
        case .text(let text):
            postText(text)
        }
    }

    // MARK: - Coordinates and flags

    private func point(_ x: Double, _ y: Double) -> CGPoint {
        let nx = min(max(x, 0), 1)
        let ny = min(max(y, 0), 1)
        return CGPoint(
            x: region.minX + nx * region.width,
            y: region.minY + ny * region.height
        )
    }

    private func flags(_ modifiers: KeyModifiers) -> CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        return flags
    }

    // MARK: - Posting

    private func postMouse(
        _ type: CGEventType,
        at location: CGPoint,
        button: PointerButton,
        flags: CGEventFlags,
        clickCount: Int? = nil
    ) {
        let cgButton: CGMouseButton = button == .left ? .left : .right
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: location, mouseButton: cgButton) else {
            return
        }
        event.flags = flags
        if let clickCount {
            event.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
        }
        event.post(tap: .cghidEventTap)
    }

    private func postKey(code: UInt16, flags: CGEventFlags) {
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        usleep(12_000)
        up.post(tap: .cghidEventTap)
    }

    private func postText(_ text: String) {
        let units = Array(text.utf16)
        guard !units.isEmpty else { return }
        var offset = 0
        while offset < units.count {
            let chunk = Array(units[offset..<min(offset + 20, units.count)])
            for isDown in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: isDown) else { continue }
                event.flags = []
                chunk.withUnsafeBufferPointer { buffer in
                    if let base = buffer.baseAddress {
                        event.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: base)
                    }
                }
                event.post(tap: .cghidEventTap)
            }
            offset += chunk.count
            usleep(1_500)
        }
    }
}
