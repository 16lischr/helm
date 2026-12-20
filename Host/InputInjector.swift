import CoreGraphics
import Foundation
import HelmKit

/// Turns trackpad-style Helm input events into macOS Quartz events.
///
/// The client never sends absolute pointer coordinates. `pointerMove` deltas
/// are applied relative to the Mac's current cursor position, so the pointer
/// stays wherever it already was under the user's last known position and
/// only moves when they drag.
final class InputInjector: @unchecked Sendable {
    private let region: CGRect
    private let source = CGEventSource(stateID: .hidSystemState)
    private let lock = NSLock()
    private var cursor: CGPoint
    private var heldButton: PointerButton?
    private var scrollRemainderX: Double = 0
    private var scrollRemainderY: Double = 0

    /// How far the Mac cursor travels per point of finger travel on the device.
    private let pointerScale: CGFloat = 1.8
    /// Scroll speed multiplier; also smooths Retina pixel scrolling.
    private let scrollScale: Double = 1.8

    /// `region` is the display's bounds in global Quartz coordinates (points, top-left origin).
    init(region: CGRect) {
        self.region = region
        let current = CGEvent(source: nil)?.location ?? CGPoint(x: region.midX, y: region.midY)
        // If the cursor is on another display, start centred on the display Helm captures.
        self.cursor = region.contains(current) ? current : CGPoint(x: region.midX, y: region.midY)
    }

    convenience init(displayID: CGDirectDisplayID) {
        self.init(region: CGDisplayBounds(displayID))
    }

    func handle(_ event: InputEvent) {
        lock.lock()
        defer { lock.unlock() }
        switch event {
        case .pointerMove(let dx, let dy, let modifiers):
            // When no button is held, start from where the Mac's pointer really
            // is (it may have been moved locally or warped by an app).
            if heldButton == nil {
                syncCursorFromSystem()
            }
            cursor = clamped(CGPoint(
                x: cursor.x + CGFloat(dx) * pointerScale,
                y: cursor.y + CGFloat(dy) * pointerScale
            ))
            let type: CGEventType
            let button: PointerButton
            if let heldButton {
                type = heldButton == .left ? .leftMouseDragged : .rightMouseDragged
                button = heldButton
            } else {
                type = .mouseMoved
                button = .left
            }
            postMouse(type, at: cursor, button: button, flags: flags(modifiers))

        case .mouseDown(let button, let modifiers):
            syncCursorFromSystem()
            heldButton = button
            postMouse(
                button == .left ? .leftMouseDown : .rightMouseDown,
                at: cursor,
                button: button,
                flags: flags(modifiers)
            )

        case .mouseUp(let button, let modifiers):
            postMouse(
                button == .left ? .leftMouseUp : .rightMouseUp,
                at: cursor,
                button: button,
                flags: flags(modifiers)
            )
            if heldButton == button {
                heldButton = nil
            }

        case .click(let button, let count, let modifiers):
            syncCursorFromSystem()
            let eventFlags = flags(modifiers)
            // Make sure the pointer is on the captured display and at the tracked position.
            postMouse(.mouseMoved, at: cursor, button: .left, flags: [])
            postMouse(
                button == .left ? .leftMouseDown : .rightMouseDown,
                at: cursor,
                button: button,
                flags: eventFlags,
                clickCount: count
            )
            usleep(12_000)
            postMouse(
                button == .left ? .leftMouseUp : .rightMouseUp,
                at: cursor,
                button: button,
                flags: eventFlags,
                clickCount: count
            )

        case .scroll(let dx, let dy, let modifiers):
            syncCursorFromSystem()
            scrollRemainderX += dx * scrollScale
            scrollRemainderY += dy * scrollScale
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
                scroll.location = cursor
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

    private func syncCursorFromSystem() {
        if let location = CGEvent(source: nil)?.location, region.contains(location) {
            cursor = location
        }
    }

    private func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, region.minX), region.maxX - 1),
            y: min(max(point.y, region.minY), region.maxY - 1)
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
