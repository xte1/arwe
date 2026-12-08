import SwiftUI

struct GlassSurface: ViewModifier {
    var cornerRadius: CGFloat = 32
    var opacity: Double = 1

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                shape.fill(.ultraThinMaterial).opacity(opacity)
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.06), .white.opacity(0.2)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
    }
}

struct ParallaxEffect: ViewModifier {
    @Environment(SpatialState.self) private var spatial
    @Environment(MotionEngine.self) private var motion
    private let strength: CGFloat

    init(strength: CGFloat = 1) {
        self.strength = strength
    }

    func body(content: Content) -> some View {
        let amount = spatial.parallaxEnabled ? CGFloat(spatial.parallaxSensitivity) * strength : 0
        let roll = motion.rollOffset * amount
        let pitch = motion.pitchOffset * amount
        content
            .rotation3DEffect(.degrees(Double(roll) * 6), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .rotation3DEffect(.degrees(Double(-pitch) * 6), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            .offset(x: roll * 12, y: pitch * 12)
    }
}

struct GlassWindowModifier: ViewModifier {
    @Environment(SpatialState.self) private var spatial
    let app: SpatialAppID
    let bounds: CGSize

    @GestureState private var dragTranslation: CGSize = .zero
    @State private var handBase: CGSize?

    func body(content: Content) -> some View {
        let stored = spatial.windowOffsets[app] ?? .zero

        VStack(spacing: 0) {
            titleBar
            Divider().overlay(.white.opacity(0.15))
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .modifier(GlassSurface(opacity: spatial.windowOpacity))
        .modifier(ParallaxEffect())
        .offset(x: stored.width + dragTranslation.width, y: stored.height + dragTranslation.height)
    }

    private var titleBar: some View {
        HStack(spacing: 8) {
            Image(systemName: app.symbol).foregroundStyle(app.tint)
            Text(app.title).font(.headline).lineLimit(1)
            Spacer(minLength: 4)
            barButton("scope", label: "Recenter") { spatial.recenter() }
            if app != .launcher {
                barButton("minus", label: "Minimize") { spatial.minimize() }
                barButton("xmark", label: "Close") { spatial.close(app) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .gesture(dragGesture)
        .handTarget(onDrag: { _, translation, _ in
            let base = handBase ?? spatial.windowOffsets[app] ?? .zero
            handBase = base
            spatial.windowOffsets[app] = clamped(base, adding: translation)
        }, onDragEnd: {
            handBase = nil
        })
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .updating($dragTranslation) { value, state, _ in
                state = value.translation
            }
            .onEnded { value in
                let stored = spatial.windowOffsets[app] ?? .zero
                spatial.windowOffsets[app] = clamped(stored, adding: value.translation)
                Haptics.tap()
            }
    }

    private func clamped(_ base: CGSize, adding translation: CGSize) -> CGSize {
        let limitX = bounds.width * 0.4
        let limitY = bounds.height * 0.4
        return CGSize(width: max(-limitX, min(limitX, base.width + translation.width)),
                      height: max(-limitY, min(limitY, base.height + translation.height)))
    }

    private func barButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            withAnimation(.spring(duration: 0.4)) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(.white.opacity(0.12), in: Circle())
        }
        .buttonStyle(SpatialPressStyle())
        .accessibilityLabel(label)
        .handTap(action)
    }
}

struct SpatialPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .brightness(configuration.isPressed ? 0.15 : 0)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

extension View {
    func spatialWindow(_ app: SpatialAppID, bounds: CGSize) -> some View {
        modifier(GlassWindowModifier(app: app, bounds: bounds))
    }
}
