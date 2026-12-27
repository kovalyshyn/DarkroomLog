import AVFoundation
import ImageIO
import Observation

enum MeterCameraState {
    case idle, running, denied, unavailable
}

struct MeterLens: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    var isWide = true
}

/// Main-actor face of the meter camera. Frames never leave memory: each one is reduced
/// to a `MeterFrame` (38 numbers) on the capture queue and then dropped.
@Observable
final class MeterCamera {
    private(set) var state: MeterCameraState = .idle
    /// Latest analysed frame, refreshed about five times a second while running.
    private(set) var latestFrame: MeterFrame?
    private(set) var lenses: [MeterLens] = []
    private(set) var selectedLensID: String?
    private(set) var spotAngleDegrees: Double?
    /// Extra EV added to every reading taken through a non-wide lens (Settings → Meter → Tele trim).
    var teleTrimEV: Double = 0

    private var activeTrimEV: Double {
        lenses.first(where: { $0.id == selectedLensID })?.isWide == false ? teleTrimEV : 0
    }

    @ObservationIgnored private let pipeline = MeterCapturePipeline()
    @ObservationIgnored private var wantsRunning = false
    @ObservationIgnored private var isStarting = false
    /// Bumped by every stop(), so a start that was overtaken by stop-then-start knows to start the session again.
    @ObservationIgnored private var stopGeneration = 0

    var session: AVCaptureSession { pipeline.session }

    init() {
        pipeline.onFrame = { [weak self] frame in
            Task { @MainActor [weak self] in self?.receive(frame) }
        }
    }

    /// Asks for permission if needed, then configures and starts the session off the main thread.
    /// Safe to call repeatedly.
    func start() async {
        wantsRunning = true
        guard state != .running, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                state = .denied
                return
            }
        default:
            state = .denied
            return
        }

        var setup: MeterCapturePipeline.Setup?
        var generation: Int
        repeat {
            generation = stopGeneration
            setup = await pipeline.start(lensID: selectedLensID)
        } while wantsRunning && generation != stopGeneration
        guard wantsRunning else {
            pipeline.stop()
            return
        }
        guard let setup else {
            state = .unavailable
            return
        }
        apply(setup)
        state = .running
    }

    func stop() {
        wantsRunning = false
        stopGeneration += 1
        latestFrame = nil
        if state == .running { state = .idle }
        pipeline.stop()
    }

    func selectLens(_ id: String) {
        guard id != selectedLensID, state == .running else { return }
        selectedLensID = id
        latestFrame = nil
        Task {
            guard let setup = await pipeline.start(lensID: id) else { return }
            guard wantsRunning else {
                pipeline.stop()
                return
            }
            apply(setup)
        }
    }

    /// Keeps the analysed buffer oriented like the screen so zone cells line up with the preview.
    func setRotationAngle(_ angle: CGFloat) {
        pipeline.setRotationAngle(angle)
    }

    /// Waits for auto-exposure to settle (at most a second), then returns the next analysed frames.
    /// Empty when the camera is not running.
    func captureFrames(count: Int = 3) async -> [MeterFrame] {
        guard state == .running else { return [] }
        let trim = activeTrimEV
        return await pipeline.capture(count: count).map { $0.shifted(by: trim) }
    }

    private func receive(_ frame: MeterFrame) {
        guard state == .running else { return }
        latestFrame = frame.shifted(by: activeTrimEV)
    }

    #if DEBUG
    /// Feeds a frame as if the camera had delivered it: the simulator has no camera.
    func simulate(_ frame: MeterFrame) {
        state = .running
        receive(frame)
    }
    #endif

    private func apply(_ setup: MeterCapturePipeline.Setup) {
        lenses = setup.lenses
        selectedLensID = setup.selectedLensID
        spotAngleDegrees = setup.spotAngleDegrees
    }
}

/// Owns the capture session and does all the work off the main actor.
nonisolated final class MeterCapturePipeline: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    struct Setup: Sendable {
        let lenses: [MeterLens]
        let selectedLensID: String
        let spotAngleDegrees: Double?
    }

    private struct Waiter {
        let id: Int
        let count: Int
        let settleDeadline: CFAbsoluteTime
        var frames: [MeterFrame] = []
        let continuation: CheckedContinuation<[MeterFrame], Never>
    }

    let session = AVCaptureSession()
    var onFrame: (@Sendable (MeterFrame) -> Void)?

    /// Serial: session configuration and every sample-buffer callback run here, so the state below needs no lock.
    private let queue = DispatchQueue(label: "meter.capture")
    private let output = AVCaptureVideoDataOutput()
    private var device: AVCaptureDevice?
    private var rotationAngle: CGFloat = 90
    private var waiter: Waiter?
    private var nextWaiterID = 0
    private var lastPublish: CFAbsoluteTime = 0

    private static let publishInterval: CFAbsoluteTime = 0.2
    private static let settleTimeout: CFAbsoluteTime = 1.0
    private static let captureTimeout: Double = 2.5
    /// Slowest frame rate auto-exposure may drop to in the dark (longest exposure ≈ 1/8 s).
    private static let minFrameRate: Double = 8

    func start(lensID: String?) async -> Setup? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.configureAndRun(lensID: lensID)) }
        }
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
            self.finishWaiter()
        }
    }

    func setRotationAngle(_ angle: CGFloat) {
        queue.async {
            self.rotationAngle = angle
            self.applyRotation()
        }
    }

    func capture(count: Int) async -> [MeterFrame] {
        await withCheckedContinuation { continuation in
            queue.async {
                guard self.session.isRunning, self.waiter == nil else {
                    continuation.resume(returning: [])
                    return
                }
                self.nextWaiterID += 1
                let id = self.nextWaiterID
                self.waiter = Waiter(id: id, count: max(1, count),
                                     settleDeadline: CFAbsoluteTimeGetCurrent() + Self.settleTimeout,
                                     continuation: continuation)
                self.queue.asyncAfter(deadline: .now() + Self.captureTimeout) {
                    if self.waiter?.id == id { self.finishWaiter() }
                }
            }
        }
    }

    // MARK: - Configuration (capture queue)

    private func configureAndRun(lensID: String?) -> Setup? {
        let discovered = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .builtInTelephotoCamera],
            mediaType: .video, position: .back).devices
        guard let wide = discovered.first(where: { $0.deviceType == .builtInWideAngleCamera }) ?? discovered.first else {
            return nil
        }
        let chosen = discovered.first(where: { $0.uniqueID == lensID }) ?? wide
        guard let input = try? AVCaptureDeviceInput(device: chosen) else { return nil }

        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            return nil
        }
        session.addInput(input)
        if !session.outputs.contains(output) {
            output.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
            ]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
            guard session.canAddOutput(output) else {
                session.commitConfiguration()
                return nil
            }
            session.addOutput(output)
        }
        applyRotation()
        session.commitConfiguration()

        device = chosen
        if !session.isRunning { session.startRunning() }
        // After startRunning: starting a preset-based session may reset frame durations set earlier.
        configureExposure(chosen)

        let wideFOV = Double(wide.activeFormat.videoFieldOfView)
        let lenses = discovered.map { lens in
            MeterLens(id: lens.uniqueID, label: Self.label(for: lens, wideFOV: wideFOV, isWide: lens == wide), isWide: lens == wide)
        }
        return Setup(lenses: lenses, selectedLensID: chosen.uniqueID, spotAngleDegrees: Self.spotAngle(for: chosen))
    }

    private func configureExposure(_ device: AVCaptureDevice) {
        guard (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }

        // The tone curve must stay as close to plain Rec. 709 as the camera allows.
        if device.activeFormat.isVideoHDRSupported {
            device.automaticallyAdjustsVideoHDREnabled = false
            device.isVideoHDREnabled = false
        }
        // Local tone mapping makes an area's brightness depend on its surroundings, which no calibration can undo.
        if device.activeFormat.isGlobalToneMappingSupported {
            device.isGlobalToneMappingEnabled = true
        }
        if device.isExposurePointOfInterestSupported {
            device.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5)
        }
        if device.isExposureModeSupported(.continuousAutoExposure) {
            device.exposureMode = .continuousAutoExposure
        }
        device.setExposureTargetBias(0, completionHandler: nil)

        // Let auto-exposure slow the frame rate in the dark; in normal light it stays at 30 fps.
        let ranges = device.activeFormat.videoSupportedFrameRateRanges
        if ranges.contains(where: { $0.minFrameRate <= Self.minFrameRate && $0.maxFrameRate >= 30 }) {
            device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
            device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: CMTimeScale(Self.minFrameRate))
        }
    }

    private func applyRotation() {
        guard let connection = output.connection(with: .video),
              connection.isVideoRotationAngleSupported(rotationAngle) else { return }
        connection.videoRotationAngle = rotationAngle
    }

    private static func label(for lens: AVCaptureDevice, wideFOV: Double, isWide: Bool) -> String {
        if isWide { return "1×" }
        let fov = Double(lens.activeFormat.videoFieldOfView)
        guard fov > 0, wideFOV > 0 else { return String(localized: "Tele") }
        let ratio = tan(wideFOV * .pi / 360) / tan(fov * .pi / 360)
        return "\(Int(ratio.rounded()))×"
    }

    /// Approximate angle of the spot circle, from the active format's field of view.
    private static func spotAngle(for device: AVCaptureDevice) -> Double? {
        let format = device.activeFormat
        let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        let longSide = Double(max(size.width, size.height)), shortSide = Double(min(size.width, size.height))
        let fov = Double(format.videoFieldOfView)
        guard fov > 0, longSide > 0 else { return nil }
        let halfShortTan = tan(fov * .pi / 360) * shortSide / longSide
        return 2 * atan(halfShortTan * MeterTuning.spotDiameterFraction) * 180 / .pi
    }

    // MARK: - Frames (capture queue)

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = CFAbsoluteTimeGetCurrent()
        let settling = (device?.isAdjustingExposure ?? false) && now < (waiter?.settleDeadline ?? 0)
        let neededForCapture = waiter != nil && !settling
        let neededForPreview = now - lastPublish >= Self.publishInterval
        guard neededForCapture || neededForPreview,
              let frame = analyze(sampleBuffer) else { return }

        if neededForPreview {
            lastPublish = now
            onFrame?(frame)
        }
        if neededForCapture, var current = waiter {
            current.frames.append(frame)
            waiter = current
            if current.frames.count >= current.count { finishWaiter() }
        }
    }

    private func finishWaiter() {
        guard let current = waiter else { return }
        waiter = nil
        current.continuation.resume(returning: current.frames)
    }

    private func analyze(_ sampleBuffer: CMSampleBuffer) -> MeterFrame? {
        guard let exposure = exposure(for: sampleBuffer),
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              CVPixelBufferGetPlaneCount(pixelBuffer) >= 1 else { return nil }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else { return nil }
        let width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        let luma = UnsafeBufferPointer(start: base.assumingMemoryBound(to: UInt8.self), count: bytesPerRow * height)
        return FrameAnalyzer.analyze(luma: luma, width: width, height: height, bytesPerRow: bytesPerRow, exposure: exposure)
    }

    /// Exposure of this very frame from its metadata; the device's current values when the frame carries none.
    private func exposure(for sampleBuffer: CMSampleBuffer) -> FrameExposure? {
        guard let device else { return nil }
        var aperture = Double(device.lensAperture)
        var duration = device.exposureDuration.seconds
        var iso = Double(device.iso)
        var brightness: Double?

        if let exif = CMGetAttachment(sampleBuffer, key: kCGImagePropertyExifDictionary, attachmentModeOut: nil) as? [String: Any] {
            if let t = (exif[kCGImagePropertyExifExposureTime as String] as? NSNumber)?.doubleValue, t > 0 { duration = t }
            if let f = (exif[kCGImagePropertyExifFNumber as String] as? NSNumber)?.doubleValue, f > 0 { aperture = f }
            if let s = (exif[kCGImagePropertyExifISOSpeedRatings as String] as? [NSNumber])?.first?.doubleValue, s > 0 { iso = s }
            brightness = (exif[kCGImagePropertyExifBrightnessValue as String] as? NSNumber)?.doubleValue
        }
        guard aperture > 0, duration > 0, duration.isFinite, iso > 0 else { return nil }

        // The limit check uses the device's own ISO: frame metadata may not be on the same scale as maxISO.
        let maxISO = Double(device.activeFormat.maxISO)
        let caps = [device.activeVideoMaxFrameDuration.seconds, device.activeFormat.maxExposureDuration.seconds,
                    device.activeMaxExposureDuration.seconds].filter { $0.isFinite && $0 > 0 }
        let atLimit: Bool
        if let maxDuration = caps.min() {
            atLimit = Double(device.iso) >= 0.95 * maxISO && device.exposureDuration.seconds >= 0.95 * maxDuration
        } else {
            atLimit = false
        }
        return FrameExposure(aperture: aperture, duration: duration, iso: iso, atLimit: atLimit, brightnessValue: brightness)
    }
}
