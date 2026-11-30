#if canImport(UIKit)
import MapKit
import SwiftUI
import UIKit

/// Transparent UIKit overlay active only during Freehand manual route drawing (0.9.4 / 0.9.5).
///
/// Captures continuous single-finger drawing strokes (`minimumNumberOfTouches = 1`,
/// `maximumNumberOfTouches = 1`) and reports screen coordinates in this overlay's local
/// coordinate space (matching `MapProxy.convert(_:from: .local)`), while allowing
/// two-finger pan, pinch-zoom, and rotation to pass through uninterrupted to the
/// underlying `Map`.
struct FreehandDrawingOverlay: UIViewRepresentable {
    let isEnabled: Bool
    let minimumPointSpacing: CGFloat
    let onStrokeBegan: @MainActor (CGPoint) -> Void
    let onStrokePoint: @MainActor (CGPoint) -> Void
    let onStrokeEnded: @MainActor () -> Void
    let onStrokeCancelled: (@MainActor () -> Void)?

    init(
        isEnabled: Bool = true,
        minimumPointSpacing: CGFloat = 4,
        onStrokeBegan: @escaping @MainActor (CGPoint) -> Void,
        onStrokePoint: @escaping @MainActor (CGPoint) -> Void,
        onStrokeEnded: @escaping @MainActor () -> Void,
        onStrokeCancelled: (@MainActor () -> Void)? = nil
    ) {
        self.isEnabled = isEnabled
        self.minimumPointSpacing = max(1, minimumPointSpacing)
        self.onStrokeBegan = onStrokeBegan
        self.onStrokePoint = onStrokePoint
        self.onStrokeEnded = onStrokeEnded
        self.onStrokeCancelled = onStrokeCancelled
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            isEnabled: isEnabled,
            minimumPointSpacing: minimumPointSpacing,
            onStrokeBegan: onStrokeBegan,
            onStrokePoint: onStrokePoint,
            onStrokeEnded: onStrokeEnded,
            onStrokeCancelled: onStrokeCancelled
        )
    }

    func makeUIView(context: Context) -> FreehandDrawingHostView {
        let view = FreehandDrawingHostView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isMultipleTouchEnabled = true
        view.coordinator = context.coordinator
        context.coordinator.overlayView = view
        context.coordinator.configureAttachment()
        return view
    }

    func updateUIView(_ uiView: FreehandDrawingHostView, context: Context) {
        let coordinator = context.coordinator
        coordinator.overlayView = uiView
        coordinator.isEnabled = isEnabled
        coordinator.minimumPointSpacing = minimumPointSpacing
        coordinator.onStrokeBegan = onStrokeBegan
        coordinator.onStrokePoint = onStrokePoint
        coordinator.onStrokeEnded = onStrokeEnded
        coordinator.onStrokeCancelled = onStrokeCancelled
        coordinator.configureAttachment()
    }

    static func dismantleUIView(_ uiView: FreehandDrawingHostView, coordinator: Coordinator) {
        coordinator.teardown()
        uiView.coordinator = nil
    }

    // MARK: - Transparent Host View

    final class FreehandDrawingHostView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                coordinator?.configureAttachment()
            } else {
                coordinator?.detachRecognizer()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if window != nil {
                coordinator?.configureAttachment()
            }
        }
    }

    // MARK: - Single-Finger Pan Coordinator

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled: Bool
        var minimumPointSpacing: CGFloat
        var onStrokeBegan: @MainActor (CGPoint) -> Void
        var onStrokePoint: @MainActor (CGPoint) -> Void
        var onStrokeEnded: @MainActor () -> Void
        var onStrokeCancelled: (@MainActor () -> Void)?

        weak var overlayView: FreehandDrawingHostView?
        private weak var attachedTargetView: UIView?
        private var isStrokeActive = false
        private var lastEmittedPoint: CGPoint?

        private lazy var panRecognizer: UIPanGestureRecognizer = {
            let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            recognizer.minimumNumberOfTouches = 1
            recognizer.maximumNumberOfTouches = 1
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            return recognizer
        }()

        init(
            isEnabled: Bool,
            minimumPointSpacing: CGFloat,
            onStrokeBegan: @escaping @MainActor (CGPoint) -> Void,
            onStrokePoint: @escaping @MainActor (CGPoint) -> Void,
            onStrokeEnded: @escaping @MainActor () -> Void,
            onStrokeCancelled: (@MainActor () -> Void)?
        ) {
            self.isEnabled = isEnabled
            self.minimumPointSpacing = minimumPointSpacing
            self.onStrokeBegan = onStrokeBegan
            self.onStrokePoint = onStrokePoint
            self.onStrokeEnded = onStrokeEnded
            self.onStrokeCancelled = onStrokeCancelled
        }

        func configureAttachment() {
            guard let overlayView else { return }

            guard isEnabled else {
                panRecognizer.isEnabled = false
                overlayView.isUserInteractionEnabled = false
                finishActiveStrokeIfNeeded(cancelled: true)
                detachRecognizer()
                return
            }

            // Prefer attaching directly to the sibling MKMapView so all multi-touch
            // gestures (2-finger pan, pinch-zoom, rotation) reach the map natively
            // while 1-finger pan is claimed exclusively by our freehand recognizer.
            if let mapView = findUnderlyingMapView(for: overlayView) {
                overlayView.isUserInteractionEnabled = false
                attachRecognizer(to: mapView)
            } else {
                // Fallback for previews/standalone hosts with no MKMapView underneath.
                overlayView.isUserInteractionEnabled = true
                attachRecognizer(to: overlayView)
            }

            panRecognizer.isEnabled = true
        }

        func detachRecognizer() {
            if let target = attachedTargetView {
                target.removeGestureRecognizer(panRecognizer)
                attachedTargetView = nil
            }
        }

        func teardown() {
            panRecognizer.isEnabled = false
            finishActiveStrokeIfNeeded(cancelled: true)
            detachRecognizer()
            overlayView = nil
        }

        private func attachRecognizer(to targetView: UIView) {
            if attachedTargetView === targetView {
                return
            }
            detachRecognizer()
            targetView.addGestureRecognizer(panRecognizer)
            attachedTargetView = targetView
        }

        @objc
        private func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard let overlayView else { return }
            let location = recognizer.location(in: overlayView)

            switch recognizer.state {
            case .began:
                guard isEnabled, recognizer.numberOfTouches == 1 else { return }
                isStrokeActive = true
                lastEmittedPoint = location
                onStrokeBegan(location)

            case .changed:
                guard isStrokeActive else { return }
                guard recognizer.numberOfTouches == 1 else {
                    finishActiveStrokeIfNeeded(cancelled: false)
                    return
                }
                if shouldEmitPoint(location) {
                    lastEmittedPoint = location
                    onStrokePoint(location)
                }

            case .ended:
                guard isStrokeActive else { return }
                if shouldEmitPoint(location) {
                    lastEmittedPoint = location
                    onStrokePoint(location)
                }
                finishActiveStrokeIfNeeded(cancelled: false)

            case .cancelled, .failed:
                finishActiveStrokeIfNeeded(cancelled: true)

            default:
                break
            }
        }

        private func shouldEmitPoint(_ point: CGPoint) -> Bool {
            guard let last = lastEmittedPoint else { return true }
            let dx = point.x - last.x
            let dy = point.y - last.y
            return hypot(dx, dy) >= minimumPointSpacing
        }

        private func finishActiveStrokeIfNeeded(cancelled: Bool) {
            guard isStrokeActive else { return }
            isStrokeActive = false
            lastEmittedPoint = nil
            if cancelled, let onStrokeCancelled {
                onStrokeCancelled()
            } else {
                onStrokeEnded()
            }
        }

        // MARK: - UIGestureRecognizerDelegate

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === panRecognizer,
                  isEnabled,
                  let overlayView,
                  gestureRecognizer.numberOfTouches == 1
            else {
                return false
            }
            let point = gestureRecognizer.location(in: overlayView)
            return overlayView.bounds.contains(point)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard gestureRecognizer === panRecognizer, isEnabled else {
                return false
            }
            // Require MKMapView's built-in pan gesture to wait for our 1-finger freehand
            // recognizer to fail. With 1 finger, freehand wins; with 2 fingers, our
            // recognizer immediately fails and MKMapView's 2-finger pan runs uninterrupted.
            // Pinch and rotation recognizers are never blocked.
            return otherGestureRecognizer is UIPanGestureRecognizer
                && otherGestureRecognizer !== gestureRecognizer
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        // MARK: - Underlying MKMapView Lookup

        private func findUnderlyingMapView(for overlayView: UIView) -> MKMapView? {
            guard let window = overlayView.window else { return nil }

            // Walk upward from the overlay's superview so we find the closest shared
            // container holding the SwiftUI Map's MKMapView before scanning the full window.
            var ancestor: UIView? = overlayView.superview
            while let current = ancestor {
                if let found = firstIntersectingMapView(in: current, overlayView: overlayView, window: window) {
                    return found
                }
                if current === window {
                    break
                }
                ancestor = current.superview
            }
            return nil
        }

        private func firstIntersectingMapView(
            in root: UIView,
            overlayView: UIView,
            window: UIWindow
        ) -> MKMapView? {
            if let mapView = root as? MKMapView {
                let overlayFrame = overlayView.convert(overlayView.bounds, to: window)
                let mapFrame = mapView.convert(mapView.bounds, to: window)
                if overlayFrame.isEmpty || mapFrame.isEmpty || overlayFrame.intersects(mapFrame) {
                    return mapView
                }
            }

            for subview in root.subviews where subview !== overlayView {
                if let match = firstIntersectingMapView(in: subview, overlayView: overlayView, window: window) {
                    return match
                }
            }
            return nil
        }
    }
}
#endif
