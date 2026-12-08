import Observation
import SwiftUI
import UIKit

/// Turns hand samples into a cursor, pinch taps, drags and scrolling.
@MainActor
@Observable
final class HandInputController {
    private(set) var cursor: CGPoint?
    private(set) var isPinching = false

    @ObservationIgnored var viewport: CGSize = .zero
    @ObservationIgnored var minimumLayer: () -> Int = { 0 }
    @ObservationIgnored let registry = HandTargetRegistry()

    @ObservationIgnored private var pinchStart: CGPoint = .zero
    @ObservationIgnored private var lastPoint: CGPoint = .zero
    @ObservationIgnored private var target: HandTargetEntry?
    @ObservationIgnored private weak var scrollView: UIScrollView?
    @ObservationIgnored private var isDragging = false
    @ObservationIgnored private var closedFrames = 0
    @ObservationIgnored private var missedFrames = 0

    private let dragThreshold: CGFloat = 30

    func process(_ sample: HandSample?) {
        guard let sample, viewport.width > 0 else {
            missedFrames += 1
            if missedFrames > 8 { reset() }
            return
        }
        missedFrames = 0

        let raw = screenPoint(sample)
        let previous = cursor ?? raw
        // Smooth small jitter heavily, but follow fast movements closely.
        let speed = hypot(raw.x - previous.x, raw.y - previous.y)
        let factor = min(0.85, max(0.25, speed / 80))
        let point = CGPoint(x: previous.x + (raw.x - previous.x) * factor,
                            y: previous.y + (raw.y - previous.y) * factor)
        cursor = point

        // Different on and off thresholds stop the pinch from flickering.
        if !isPinching {
            closedFrames = sample.pinchRatio < 0.32 ? closedFrames + 1 : 0
            if closedFrames >= 2 { beginPinch(at: point) }
        } else if sample.pinchRatio > 0.5 {
            endPinch()
        } else {
            movePinch(to: point)
        }
    }

    func reset() {
        if isDragging { target?.onDragEnd?() }
        cursor = nil
        isPinching = false
        isDragging = false
        target = nil
        scrollView = nil
        closedFrames = 0
    }

    /// Maps image coordinates onto the aspect-filled camera preview.
    private func screenPoint(_ sample: HandSample) -> CGPoint {
        let x = (sample.thumbTip.x + sample.indexTip.x) / 2
        let y = 1 - (sample.thumbTip.y + sample.indexTip.y) / 2
        let scale = max(viewport.width / sample.imageSize.width, viewport.height / sample.imageSize.height)
        let width = sample.imageSize.width * scale
        let height = sample.imageSize.height * scale
        return CGPoint(x: x * width - (width - viewport.width) / 2,
                       y: y * height - (height - viewport.height) / 2)
    }

    private func beginPinch(at point: CGPoint) {
        isPinching = true
        isDragging = false
        pinchStart = point
        lastPoint = point
        target = registry.target(at: point, minimumLayer: minimumLayer())
        scrollView = findScrollView(at: point)
        Haptics.tap()
    }

    private func movePinch(to point: CGPoint) {
        let translation = CGSize(width: point.x - pinchStart.x, height: point.y - pinchStart.y)
        if !isDragging && hypot(translation.width, translation.height) > dragThreshold {
            isDragging = true
        }
        guard isDragging else { return }

        if let target, let onDrag = target.onDrag {
            onDrag(point, translation, target.frame)
        } else if let scrollView {
            let inset = scrollView.adjustedContentInset
            let maximum = max(-inset.top, scrollView.contentSize.height - scrollView.bounds.height + inset.bottom)
            let next = scrollView.contentOffset.y - (point.y - lastPoint.y)
            scrollView.contentOffset.y = min(maximum, max(-inset.top, next))
        }
        lastPoint = point
    }

    private func endPinch() {
        if isDragging {
            target?.onDragEnd?()
        } else if let target {
            // Use the pinch start: fingers drift while they open.
            withAnimation(.spring(duration: 0.35)) {
                target.onTap?(pinchStart, target.frame)
            }
        }
        isPinching = false
        isDragging = false
        target = nil
        scrollView = nil
        closedFrames = 0
    }

    private func findScrollView(at point: CGPoint) -> UIScrollView? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        var view = window?.hitTest(point, with: nil)
        while let current = view {
            if let scroll = current as? UIScrollView { return scroll }
            view = current.superview
        }
        return nil
    }
}
