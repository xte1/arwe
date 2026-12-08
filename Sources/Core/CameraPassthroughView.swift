import AVFoundation
import Observation
import SwiftUI
import UIKit
import Vision

enum CameraStatus {
    case starting, running, denied, unavailable
}

/// Hand landmarks in Vision's normalised image space (origin bottom-left).
struct HandSample: Sendable {
    let thumbTip: CGPoint
    let indexTip: CGPoint
    /// Thumb-to-index distance divided by the size of the hand.
    let pinchRatio: CGFloat
    let imageSize: CGSize
}

/// Owns the single capture session shared by passthrough and hand tracking.
@Observable
final class CameraController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private(set) var status: CameraStatus = .starting
    private(set) var rotationAngle: CGFloat = 90

    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored var onHand: (@MainActor (HandSample?) -> Void)?
    @ObservationIgnored private let queue = DispatchQueue(label: "com.vision.spatialios.camera")
    @ObservationIgnored private let videoQueue = DispatchQueue(label: "com.vision.spatialios.hands")
    @ObservationIgnored private let output = AVCaptureVideoDataOutput()
    @ObservationIgnored private var isConfigured = false
    @ObservationIgnored private var wantsRunning = false

    func start() {
        wantsRunning = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndRun()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if !granted {
                        self.status = .denied
                    } else if self.wantsRunning {
                        self.configureAndRun()
                    }
                }
            }
        default:
            status = .denied
        }
    }

    func stop() {
        wantsRunning = false
        queue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    /// Keeps the video buffers upright for the current interface orientation.
    func setRotation(_ angle: CGFloat) {
        rotationAngle = angle
        queue.async { [weak self] in
            self?.applyRotation(angle)
        }
    }

    private func applyRotation(_ angle: CGFloat) {
        guard let connection = output.connection(with: .video),
              connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }

    private func configureAndRun() {
        let angle = rotationAngle
        queue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: device),
                      self.session.canAddInput(input) else {
                    self.publish(.unavailable)
                    return
                }
                self.session.beginConfiguration()
                self.session.sessionPreset = .hd1280x720
                self.session.addInput(input)
                self.output.alwaysDiscardsLateVideoFrames = true
                self.output.setSampleBufferDelegate(self, queue: self.videoQueue)
                if self.session.canAddOutput(self.output) {
                    self.session.addOutput(self.output)
                }
                self.session.commitConfiguration()
                self.isConfigured = true
            }
            self.applyRotation(angle)
            if !self.session.isRunning { self.session.startRunning() }
            self.publish(.running)
        }
    }

    private func publish(_ newStatus: CameraStatus) {
        DispatchQueue.main.async { [weak self] in
            self?.status = newStatus
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = 1
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up)
        try? handler.perform([request])

        let size = CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
        let sample = request.results?.first.flatMap { Self.sample(from: $0, imageSize: size) }
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.onHand?(sample)
            }
        }
    }

    private static func sample(from hand: VNHumanHandPoseObservation, imageSize: CGSize) -> HandSample? {
        func point(_ joint: VNHumanHandPoseObservation.JointName) -> CGPoint? {
            guard let found = try? hand.recognizedPoint(joint), found.confidence > 0.3 else { return nil }
            return found.location
        }
        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            hypot((a.x - b.x) * imageSize.width, (a.y - b.y) * imageSize.height)
        }

        guard let thumb = point(.thumbTip), let index = point(.indexTip),
              let indexBase = point(.indexMCP) else { return nil }

        // The wrist is often out of frame, so fall back to the knuckle width.
        let handSize: CGFloat
        if let wrist = point(.wrist) {
            handSize = distance(wrist, indexBase)
        } else if let littleBase = point(.littleMCP) {
            handSize = distance(indexBase, littleBase) * 1.4
        } else {
            return nil
        }
        guard handSize > 1 else { return nil }

        return HandSample(thumbTip: thumb, indexTip: index,
                          pinchRatio: distance(thumb, index) / handSize,
                          imageSize: imageSize)
    }
}

private final class PreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }
    var rotationAngle: CGFloat = 90 {
        didSet { setNeedsLayout() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let connection = previewLayer?.connection, connection.isVideoRotationAngleSupported(rotationAngle) {
            connection.videoRotationAngle = rotationAngle
        }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let rotationAngle: CGFloat

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.previewLayer?.session = session
        view.previewLayer?.videoGravity = .resizeAspectFill
        view.rotationAngle = rotationAngle
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        uiView.rotationAngle = rotationAngle
    }
}

struct CameraPassthroughView: View {
    @Environment(CameraController.self) private var camera

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.10, green: 0.12, blue: 0.18), .black],
                           startPoint: .top, endPoint: .bottom)

            if camera.status == .running {
                CameraPreview(session: camera.session, rotationAngle: camera.rotationAngle)
            } else if camera.status != .starting {
                Text(camera.status == .denied
                     ? "Camera access is off. Enable it in Settings."
                     : "No camera is available on this device.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(40)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }
}
