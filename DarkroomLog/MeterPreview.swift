import AVFoundation
import AVKit
import SwiftUI

/// Live camera preview, filling its (square) bounds. Also turns the volume buttons into a callback
/// through the system's capture-event interaction — no volume observation tricks.
struct MeterPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let onCaptureEvent: () -> Void
    var onRotationAngle: (CGFloat) -> Void = { _ in }

    func makeUIView(context: Context) -> MeterPreviewView {
        let view = MeterPreviewView()
        view.previewLayer.session = session
        view.onCaptureEvent = onCaptureEvent
        view.onRotationAngle = onRotationAngle
        return view
    }

    func updateUIView(_ view: MeterPreviewView, context: Context) {
        view.onCaptureEvent = onCaptureEvent
        view.onRotationAngle = onRotationAngle
        // The preview connection appears only once the session has an input, so re-apply here.
        view.updateRotation()
    }
}

final class MeterPreviewView: UIView {
    var onCaptureEvent: (() -> Void)?
    var onRotationAngle: ((CGFloat) -> Void)?
    private var reportedAngle: CGFloat?

    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        previewLayer.videoGravity = .resizeAspectFill
        addInteraction(AVCaptureEventInteraction { [weak self] event in
            // One measurement per press: act on release, ignore the press itself.
            if event.phase == .ended { self?.onCaptureEvent?() }
        })
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateRotation()
    }

    func updateRotation() {
        let angle: CGFloat = switch window?.windowScene?.interfaceOrientation {
        case .landscapeRight: 0
        case .landscapeLeft: 180
        case .portraitUpsideDown: 270
        default: 90
        }
        if let connection = previewLayer.connection,
           connection.videoRotationAngle != angle,
           connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        if reportedAngle != angle {
            reportedAngle = angle
            onRotationAngle?(angle)
        }
    }
}
