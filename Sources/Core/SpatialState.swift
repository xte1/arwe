import Observation
import SwiftUI
import UIKit

enum SpatialAppID: String, CaseIterable, Identifiable {
    case launcher, browser, youtube, notes, stage3d, media

    var id: String { rawValue }

    var title: String {
        switch self {
        case .launcher: return "Home"
        case .browser: return "Browser"
        case .youtube: return "YouTube"
        case .notes: return "Notes"
        case .stage3d: return "3D Stage"
        case .media: return "Media"
        }
    }

    var symbol: String {
        switch self {
        case .launcher: return "circle.grid.3x3.fill"
        case .browser: return "safari"
        case .youtube: return "play.rectangle.fill"
        case .notes: return "note.text"
        case .stage3d: return "cube.transparent"
        case .media: return "play.circle.fill"
        }
    }

    var isWeb: Bool {
        self == .browser || self == .youtube
    }

    var tint: Color {
        switch self {
        case .launcher: return .blue
        case .browser: return .cyan
        case .youtube: return .red
        case .notes: return .orange
        case .stage3d: return .purple
        case .media: return .pink
        }
    }
}

enum SpatialEnvironment: String, CaseIterable, Identifiable {
    case auroraDark, deepCosmos, minimalStudio, cameraPassthrough

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auroraDark: return "Aurora Dark"
        case .deepCosmos: return "Deep Cosmos"
        case .minimalStudio: return "Studio"
        case .cameraPassthrough: return "Passthrough"
        }
    }

    var symbol: String {
        switch self {
        case .auroraDark: return "sparkles"
        case .deepCosmos: return "moon.stars.fill"
        case .minimalStudio: return "square.on.square"
        case .cameraPassthrough: return "camera.fill"
        }
    }
}

@Observable
final class SpatialState {
    var activeApp: SpatialAppID = .launcher
    var openWindows: [SpatialAppID] = [.launcher]
    var windowOffsets: [SpatialAppID: CGSize] = [:]
    var environmentMode: SpatialEnvironment = .cameraPassthrough
    var handTrackingEnabled = true
    var parallaxEnabled = true
    var parallaxSensitivity = 1.0
    var windowDepthScale = 1.0
    var windowOpacity = 0.9
    var showReticle = true
    var showControlCenter = false
    var hapticsEnabled = true {
        didSet { Haptics.isEnabled = hapticsEnabled }
    }
    var recenterTrigger = UUID()

    private var lastVirtualEnvironment: SpatialEnvironment = .auroraDark

    var isPassthroughOn: Bool {
        get { environmentMode == .cameraPassthrough }
        set {
            if newValue {
                select(.cameraPassthrough)
            } else if environmentMode == .cameraPassthrough {
                environmentMode = lastVirtualEnvironment
            }
        }
    }

    func select(_ environment: SpatialEnvironment) {
        if environment != .cameraPassthrough {
            lastVirtualEnvironment = environment
        }
        environmentMode = environment
    }

    func open(_ app: SpatialAppID) {
        if !openWindows.contains(app) {
            openWindows.append(app)
        }
        activeApp = app
        showControlCenter = false
    }

    func minimize() {
        activeApp = .launcher
    }

    func close(_ app: SpatialAppID) {
        guard app != .launcher else { return }
        openWindows.removeAll { $0 == app }
        windowOffsets[app] = nil
        if activeApp == app {
            activeApp = .launcher
        }
    }

    func recenter() {
        windowOffsets = [:]
        recenterTrigger = UUID()
    }

    func resetAllSettings() {
        select(.cameraPassthrough)
        handTrackingEnabled = true
        parallaxEnabled = true
        parallaxSensitivity = 1.0
        windowDepthScale = 1.0
        windowOpacity = 0.9
        showReticle = true
        hapticsEnabled = true
        recenter()
    }
}

enum Haptics {
    static var isEnabled = true

    static func tap() {
        impact(.light)
    }

    static func heavy() {
        impact(.medium)
    }

    private static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard isEnabled else { return }
        Task { @MainActor in
            UIImpactFeedbackGenerator(style: style).impactOccurred()
        }
    }
}
