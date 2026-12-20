import HelmKit
import SwiftUI
import UIKit

/// Touch layer that turns finger gestures into remote pointer events:
///
/// * tap — left click (double/triple tap keeps click count)
/// * long press — right click
/// * one-finger drag — left-button drag
/// * two-finger drag — scroll
struct RemoteCanvasView: UIViewRepresentable {
    let aspectRatio: CGFloat
    let onClick: (CGPoint, PointerButton, Int) -> Void
    let onMouseDown: (CGPoint) -> Void
    let onMouseDrag: (CGPoint) -> Void
    let onMouseUp: (CGPoint) -> Void
    let onScroll: (CGPoint, CGFloat, CGFloat) -> Void

    func makeUIView(context: Context) -> TouchCanvasView {
        let view = TouchCanvasView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        view.isOpaque = false
        return view
    }

    func updateUIView(_ uiView: TouchCanvasView, context: Context) {
        uiView.aspectRatio = aspectRatio
        uiView.onClick = onClick
        uiView.onMouseDown = onMouseDown
        uiView.onMouseDrag = onMouseDrag
        uiView.onMouseUp = onMouseUp
        uiView.onScroll = onScroll
    }
}

final class TouchCanvasView: UIView {
    var aspectRatio: CGFloat = 1.6
    var onClick: ((CGPoint, PointerButton, Int) -> Void)?
    var onMouseDown: ((CGPoint) -> Void)?
    var onMouseDrag: ((CGPoint) -> Void)?
    var onMouseUp: ((CGPoint) -> Void)?
    var onScroll: ((CGPoint, CGFloat, CGFloat) -> Void)?

    private enum Mode {
        case idle
        case pressing
        case dragging
        case scrolling
        case consumed
    }

    private var mode: Mode = .idle
    private var activeTouches: Set<UITouch> = []
    private var primaryTouch: UITouch?
    private var startPoint: CGPoint = .zero
    private var lastDragPoint: CGPoint = .zero
    private var lastCentroid: CGPoint = .zero
    private var longPressTimer: Timer?
    private var lastScrollTime: CFTimeInterval = 0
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
                lastDragPoint = location
                mode = .pressing
                scheduleLongPress()
            } else if mode == .pressing, activeTouches.count == 2 {
                cancelLongPress()
                beginScroll()
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if mode == .scrolling {
            let points = activeTouches.map { $0.location(in: self) }
            guard points.count >= 2 else { return }
            let centroid = CGPoint(
                x: points.map(\.x).reduce(0, +) / CGFloat(points.count),
                y: points.map(\.y).reduce(0, +) / CGFloat(points.count)
            )
            let dx = centroid.x - lastCentroid.x
            let dy = centroid.y - lastCentroid.y
            lastCentroid = centroid
            let now = CACurrentMediaTime()
            if now - lastScrollTime >= 1.0 / 90.0, dx != 0 || dy != 0 {
                lastScrollTime = now
                onScroll?(normalize(centroid), dx, dy)
            }
            return
        }

        guard mode == .pressing || mode == .dragging,
              let primary = primaryTouch,
              touches.contains(where: { $0 === primary }) else {
            return
        }
        let location = primary.location(in: self)
        switch mode {
        case .pressing:
            if hypot(location.x - startPoint.x, location.y - startPoint.y) > 8 {
                cancelLongPress()
                mode = .dragging
                lastDragPoint = location
                onMouseDown?(normalize(startPoint))
                onMouseDrag?(normalize(location))
            }
        case .dragging:
            guard location != lastDragPoint else { return }
            lastDragPoint = location
            onMouseDrag?(normalize(location))
        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let location = touch.location(in: self)
            if mode == .scrolling {
                activeTouches.remove(touch)
                if touch === primaryTouch { primaryTouch = nil }
                if activeTouches.isEmpty {
                    resetInteraction()
                } else {
                    mode = .consumed
                }
                continue
            }

            activeTouches.remove(touch)
            if touch === primaryTouch {
                switch mode {
                case .pressing:
                    cancelLongPress()
                    registerTap(at: location)
                    lightHaptic.impactOccurred(intensity: 0.55)
                    onClick?(normalize(location), .left, tapCount)
                case .dragging:
                    onMouseUp?(normalize(location))
                default:
                    break
                }
                primaryTouch = nil
            }
            if activeTouches.isEmpty {
                resetInteraction()
            }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if mode == .dragging {
            onMouseUp?(normalize(lastDragPoint))
        }
        resetInteraction()
    }

    // MARK: - Gesture helpers

    private func beginScroll() {
        let points = activeTouches.map { $0.location(in: self) }
        guard points.count >= 2 else { return }
        mode = .scrolling
        lastCentroid = CGPoint(
            x: points.map(\.x).reduce(0, +) / CGFloat(points.count),
            y: points.map(\.y).reduce(0, +) / CGFloat(points.count)
        )
        lastScrollTime = 0
    }

    private func scheduleLongPress() {
        cancelLongPress()
        let timer = Timer(timeInterval: 0.42, repeats: false) { [weak self] _ in
            self?.longPressFired()
        }
        RunLoop.main.add(timer, forMode: .common)
        longPressTimer = timer
    }

    private func cancelLongPress() {
        longPressTimer?.invalidate()
        longPressTimer = nil
    }

    private func longPressFired() {
        guard mode == .pressing, let primary = primaryTouch else { return }
        let location = primary.location(in: self)
        guard hypot(location.x - startPoint.x, location.y - startPoint.y) <= 12 else { return }
        mode = .consumed
        lastTapTime = 0
        mediumHaptic.impactOccurred()
        onClick?(normalize(startPoint), .right, 1)
    }

    private func registerTap(at location: CGPoint) {
        let now = CACurrentMediaTime()
        if now - lastTapTime <= 0.34, hypot(location.x - lastTapPoint.x, location.y - lastTapPoint.y) <= 28 {
            tapCount = min(tapCount + 1, 3)
        } else {
            tapCount = 1
        }
        lastTapTime = now
        lastTapPoint = location
    }

    private func resetInteraction() {
        cancelLongPress()
        mode = .idle
        activeTouches.removeAll()
        primaryTouch = nil
    }

    /// Maps a point in view space into the aspect-fit video rect and clamps to 0...1.
    private func normalize(_ point: CGPoint) -> CGPoint {
        let size = bounds.size
        guard size.width > 0, size.height > 0, aspectRatio > 0 else { return .zero }
        let viewAspect = size.width / size.height
        var videoWidth = size.width
        var videoHeight = size.height
        if viewAspect > aspectRatio {
            videoWidth = size.height * aspectRatio
        } else {
            videoHeight = size.width / aspectRatio
        }
        let originX = (size.width - videoWidth) / 2
        let originY = (size.height - videoHeight) / 2
        let nx = min(max((point.x - originX) / videoWidth, 0), 1)
        let ny = min(max((point.y - originY) / videoHeight, 0), 1)
        return CGPoint(x: nx, y: ny)
    }
}
