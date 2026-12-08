import SwiftUI

/// A screen region the hand cursor can act on.
@MainActor
final class HandTargetEntry {
    var frame: CGRect = .zero
    var clip: CGRect?
    var layer = 0
    var isEnabled = true
    var onTap: ((CGPoint, CGRect) -> Void)?
    var onDrag: ((CGPoint, CGSize, CGRect) -> Void)?
    var onDragEnd: (() -> Void)?

    var visibleFrame: CGRect {
        guard let clip else { return frame }
        return frame.intersection(clip)
    }
}

@MainActor
final class HandTargetRegistry {
    private var entries: [ObjectIdentifier: HandTargetEntry] = [:]

    func add(_ entry: HandTargetEntry) {
        entries[ObjectIdentifier(entry)] = entry
    }

    func remove(_ entry: HandTargetEntry) {
        entries[ObjectIdentifier(entry)] = nil
    }

    /// The topmost, smallest target under the point, with some tolerance for near misses.
    func target(at point: CGPoint, minimumLayer: Int) -> HandTargetEntry? {
        let usable = entries.values.filter {
            $0.isEnabled && $0.layer >= minimumLayer && !$0.visibleFrame.isEmpty
        }
        for tolerance in [CGFloat(0), 22] {
            let hits = usable.filter {
                $0.visibleFrame.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
                    && (tolerance == 0 || $0.frame.width < 200)
            }
            let best = hits.min {
                if $0.layer != $1.layer { return $0.layer > $1.layer }
                return $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height
            }
            if let best { return best }
        }
        return nil
    }
}

private struct HandEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

private struct HandLayerKey: EnvironmentKey {
    static let defaultValue = 0
}

private struct HandClipKey: EnvironmentKey {
    static let defaultValue: CGRect? = nil
}

extension EnvironmentValues {
    var handEnabled: Bool {
        get { self[HandEnabledKey.self] }
        set { self[HandEnabledKey.self] = newValue }
    }
    var handLayer: Int {
        get { self[HandLayerKey.self] }
        set { self[HandLayerKey.self] = newValue }
    }
    var handClip: CGRect? {
        get { self[HandClipKey.self] }
        set { self[HandClipKey.self] = newValue }
    }
}

private struct HandTargetModifier: ViewModifier {
    @Environment(HandInputController.self) private var hand
    @Environment(\.handEnabled) private var handEnabled
    @Environment(\.handLayer) private var layer
    @Environment(\.handClip) private var clip
    @Environment(\.isEnabled) private var isEnabled
    @State private var entry = HandTargetEntry()

    let onTap: ((CGPoint, CGRect) -> Void)?
    let onDrag: ((CGPoint, CGSize, CGRect) -> Void)?
    let onDragEnd: (() -> Void)?

    func body(content: Content) -> some View {
        // The entry is not observable, so refreshing it here causes no redraw.
        entry.layer = layer
        entry.clip = clip
        entry.isEnabled = handEnabled && isEnabled
        entry.onTap = onTap
        entry.onDrag = onDrag
        entry.onDragEnd = onDragEnd

        return content
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                entry.frame = frame
            }
            .onAppear { hand.registry.add(entry) }
            .onDisappear { hand.registry.remove(entry) }
    }
}

/// Stops targets scrolled out of a scroll view from being picked.
private struct HandClipModifier: ViewModifier {
    @State private var frame: CGRect?

    func body(content: Content) -> some View {
        content
            .environment(\.handClip, frame)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { newFrame in
                frame = newFrame
            }
    }
}

extension View {
    func handTarget(onTap: ((CGPoint, CGRect) -> Void)? = nil,
                    onDrag: ((CGPoint, CGSize, CGRect) -> Void)? = nil,
                    onDragEnd: (() -> Void)? = nil) -> some View {
        modifier(HandTargetModifier(onTap: onTap, onDrag: onDrag, onDragEnd: onDragEnd))
    }

    func handTap(_ action: @escaping () -> Void) -> some View {
        handTarget(onTap: { _, _ in action() })
    }

    /// Lets a pinch tap or drag set a slider's value.
    func handSlider(_ value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        let set: (CGPoint, CGRect) -> Void = { point, frame in
            let fraction = Double(min(1, max(0, (point.x - frame.minX) / max(1, frame.width))))
            value.wrappedValue = range.lowerBound + fraction * (range.upperBound - range.lowerBound)
        }
        return handTarget(onTap: set, onDrag: { point, _, frame in set(point, frame) })
    }

    func handClipping() -> some View {
        modifier(HandClipModifier())
    }
}
