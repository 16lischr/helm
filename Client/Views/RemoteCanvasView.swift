import HelmKit
import SwiftUI
import UIKit

/// Trackpad-style touch surface. It never teleports the pointer to the finger:
///
/// * one-finger drag — moves the pointer relative to its current position
/// * tap — left click at the pointer (double/triple tap keeps click count)
/// * hold, then drag — holds the left button and drags (select / move windows)
/// * two-finger tap — right click at the pointer
/// * two-finger drag — scroll
struct RemoteCanvasView: UIViewRepresentable {
    let onClick: (PointerButton, Int) -> Void
    let onPointerMove: (CGFloat, CGFloat) -> Void
    let onMouseDown: (PointerButton) -> Void
    let onMouseUp: (PointerButton) -> Void
    let onScroll: (CGFloat, CGFloat) -> Void

    func makeUIView(context: Context) -> TouchCanvasView {
        let view = TouchCanvasView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        view.isOpaque = false
        return view
    }

    func updateUIView(_ uiView: TouchCanvasView, context: Context) {
        uiView.onClick = onClick
        uiView.onPointerMove = onPointerMove
        uiView.onMouseDown = onMouseDown
        uiView.onMouseUp = onMouseUp
        uiView.onScroll = onScroll
    }
}

final class TouchCanvasView: UIView {
    var onClick: ((PointerButton, Int) -> Void)?
    var onPointerMove: ((CGFloat, CGFloat) -> Void)?
    var onMouseDown: ((PointerButton) -> Void)?
    var onMouseUp: ((PointerButton) -> Void)?
    var onScroll: ((CGFloat, CGFloat) -> Void)?

    private enum Mode {
        case idle
        case pressing      // finger is down, pointer has not moved yet: tap or grab candidate
        case moving        // pointer is moving, no button held
        case grabbing      // left button is held; pointer movement becomes a drag
        case scrolling     // two fingers: scroll or right-click candidate
        case consumed      // gesture is over; ignore remaining fingers until all lift
    }

    private let tapSlop: CGFloat = 6
    private let scrollSlop: CGFloat = 8
    private let longPressDelay: TimeInterval = 0.40
    private let twoFingerTapMaxDuration: TimeInterval = 0.45
    private let multiTapWindow: CFTimeInterval = 0.34
    private let multiTapDistance: CGFloat = 28

    private var mode: Mode = .idle
    private var activeTouches: Set<UITouch> = []
    private var scrollTouches: [UITouch] = []
    private var primaryTouch: UITouch?
    private var startPoint: CGPoint = .zero
    private var lastPoint: CGPoint = .zero
    private var lastCentroid: CGPoint = .zero
    private var longPressTimer: Timer?
    private var lastScrollTime: CFTimeInterval = 0
    private var twoFingerStartTime: CFTimeInterval = 0
    private var twoFingerMoved = false
    private var twoFingerTapPending = false
    private var twoFingerTravel: CGFloat = 0
    private var pendingScrollDX: CGFloat = 0
    private var pendingScrollDY: CGFloat = 0
    private var lastTapTime: CFTimeInterval = 0
    private var lastTapPoint: CGPoint = .zero
    private var tapCount = 1

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)

    // MARK: - Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            activeTouches.insert(touch)
            let location = touch.location(in: self)

            if primaryTouch == nil {
                primaryTouch = touch
                startPoint = location
                lastPoint = location
                mode = .pressing
                scheduleLongPress()
            } else if mode == .pressing, scrollTouches.isEmpty, activeTouches.count == 2 {
                // A second finger joined before the pointer moved: scroll / right-click.
                cancelLongPress()
                mode = .scrolling
                scrollTouches = activeTouches.filter { $0 === primaryTouch || $0 === touch }
                twoFingerMoved = false
                twoFingerTapPending = false
                twoFingerTravel = 0
                pendingScrollDX = 0
                pendingScrollDY = 0
                lastScrollTime = 0
                twoFingerStartTime = CACurrentMediaTime()
                lastCentroid = centroid(of: scrollTouches)
            }
            // Extra fingers during moving/grabbing/scrolling are tracked so the
            // gesture only resets once every finger has lifted, but are ignored.
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        switch mode {
        case .scrolling:
            let live = scrollTouches.filter { activeTouches.contains($0) }
            guard live.count >= 2 else { return }
            let centroid = centroid(of: live)
            let dx = centroid.x - lastCentroid.x
            let dy = centroid.y - lastCentroid.y
            lastCentroid = centroid
            guard dx != 0 || dy != 0 else { return }

            if !twoFingerMoved {
                twoFingerTravel += hypot(dx, dy)
                pendingScrollDX += dx
                pendingScrollDY += dy
                guard twoFingerTravel > scrollSlop else { return }
                twoFingerMoved = true
                twoFingerTapPending = false
                let initialX = pendingScrollDX
                let initialY = pendingScrollDY
                pendingScrollDX = 0
                pendingScrollDY = 0
                lastScrollTime = CACurrentMediaTime()
                onScroll?(initialX, initialY)
                return
            }

            let now = CACurrentMediaTime()
            if now - lastScrollTime >= 1.0 / 120.0 {
                lastScrollTime = now
                onScroll?(dx, dy)
            }

        case .pressing, .moving, .grabbing:
            guard let primary = primaryTouch,
                  touches.contains(where: { $0 === primary }) else {
                return
            }
            let location = primary.location(in: self)
            switch mode {
            case .pressing:
                let travel = hypot(location.x - startPoint.x, location.y - startPoint.y)
                guard travel > tapSlop else { return }
                cancelLongPress()
                mode = .moving
                lastTapTime = 0
                let dx = location.x - startPoint.x
                let dy = location.y - startPoint.y
                lastPoint = location
                onPointerMove?(dx, dy)
            case .moving, .grabbing:
                let dx = location.x - lastPoint.x
                let dy = location.y - lastPoint.y
                guard dx != 0 || dy != 0 else { return }
                lastPoint = location
                onPointerMove?(dx, dy)
            default:
                break
            }

        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            activeTouches.remove(touch)

            switch mode {
            case .scrolling:
                scrollTouches.removeAll { $0 === touch }
                if scrollTouches.count < 2 {
                    twoFingerTapPending = !twoFingerMoved
                    scrollTouches.removeAll()
                    if activeTouches.isEmpty {
                        finishTwoFingerTapIfNeeded()
                        resetInteraction()
                    } else {
                        mode = .consumed
                    }
                }

            case .consumed:
                if activeTouches.isEmpty {
                    finishTwoFingerTapIfNeeded()
                    resetInteraction()
                }

            case .pressing:
                if touch === primaryTouch {
                    cancelLongPress()
                    registerTap(at: touch.location(in: self))
                    lightHaptic.impactOccurred(intensity: 0.55)
                    onClick?(.left, tapCount)
                    primaryTouch = nil
                }
                if activeTouches.isEmpty { resetInteraction() }

            case .moving:
                if touch === primaryTouch { primaryTouch = nil }
                if activeTouches.isEmpty { resetInteraction() }

            case .grabbing:
                if touch === primaryTouch {
                    primaryTouch = nil
                    onMouseUp?(.left)
                }
                if activeTouches.isEmpty { resetInteraction() }

            case .idle:
                break
            }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if mode == .grabbing {
            onMouseUp?(.left)
        }
        resetInteraction()
    }

    // MARK: - Gesture helpers

    private func scheduleLongPress() {
        cancelLongPress()
        let timer = Timer(timeInterval: longPressDelay, repeats: false) { [weak self] _ in
            self?.longPressFired()
        }
        RunLoop.main.add(timer, forMode: .common)
        longPressTimer = timer
    }

    private func cancelLongPress() {
        longPressTimer?.invalidate()
        longPressTimer = nil
    }

    /// Holding still without moving presses the left button at the pointer's
    /// current location. Dragging from here sends drag events; lifting releases.
    private func longPressFired() {
        guard mode == .pressing, let primary = primaryTouch else { return }
        let location = primary.location(in: self)
        guard hypot(location.x - startPoint.x, location.y - startPoint.y) <= tapSlop + 2 else { return }
        mode = .grabbing
        lastTapTime = 0
        mediumHaptic.impactOccurred(intensity: 0.8)
        onMouseDown?(.left)
    }

    private func finishTwoFingerTapIfNeeded() {
        guard twoFingerTapPending else { return }
        twoFingerTapPending = false
        guard CACurrentMediaTime() - twoFingerStartTime <= twoFingerTapMaxDuration else { return }
        lastTapTime = 0
        mediumHaptic.impactOccurred(intensity: 0.7)
        onClick?(.right, 1)
    }

    private func registerTap(at location: CGPoint) {
        let now = CACurrentMediaTime()
        if now - lastTapTime <= multiTapWindow,
           hypot(location.x - lastTapPoint.x, location.y - lastTapPoint.y) <= multiTapDistance {
            tapCount = min(tapCount + 1, 3)
        } else {
            tapCount = 1
        }
        lastTapTime = now
        lastTapPoint = location
    }

    private func centroid(of touches: [UITouch]) -> CGPoint {
        let points = touches.map { $0.location(in: self) }
        guard !points.isEmpty else { return .zero }
        let count = CGFloat(points.count)
        return CGPoint(
            x: points.map(\.x).reduce(0, +) / count,
            y: points.map(\.y).reduce(0, +) / count
        )
    }

    private func resetInteraction() {
        cancelLongPress()
        mode = .idle
        activeTouches.removeAll()
        scrollTouches.removeAll()
        primaryTouch = nil
        twoFingerMoved = false
        twoFingerTapPending = false
        twoFingerTravel = 0
        pendingScrollDX = 0
        pendingScrollDY = 0
    }
}
