import AVFoundation
import Foundation
import Vision
import os.log

private let log = OSLog(subsystem: "com.thelazydeveloper.dorso", category: "CameraDetector")

/// Camera-based posture detection using Vision framework
class CameraPostureDetector: NSObject, PostureDetector {
    private enum LifecycleState {
        case stopped
        case starting
        case running
    }

    // MARK: - PostureDetector Protocol

    let trackingSource: TrackingSource = .camera

    var isAvailable: Bool {
        let status = cameraAuthorizationStatus()
        return status == .authorized || status == .notDetermined
    }

    private(set) var isActive: Bool = false

    /// Whether the camera has delivered and analyzed a frame since it was started.
    /// The capture session starts asynchronously, so this stays false while the
    /// camera is still warming up (the camera's equivalent of "AirPods in ears").
    var isConnected: Bool { hasReceivedFrame }

    /// Fires on the main queue when the first frame is analyzed after start, and when the camera stops
    var onConnectionStateChange: ((Bool) -> Void)?

    private var hasReceivedFrame = false

    /// Camera permission is handled separately via AVCaptureDevice
    var isAuthorized: Bool { true }

    /// Camera authorization is handled in start() - this is a no-op
    func requestAuthorization(completion: @escaping (Bool) -> Void) {
        switch cameraAuthorizationStatus() {
        case .authorized:
            completion(true)
        case .notDetermined:
            requestCameraAccess { granted in
                completion(granted)
            }
        default:
            completion(false)
        }
    }

    var unavailableReason: String? {
        let status = cameraAuthorizationStatus()
        switch status {
        case .denied:
            return "Camera access denied. Enable in System Settings > Privacy & Security > Camera."
        case .restricted:
            return "Camera access is restricted on this device."
        default:
            if getAvailableCameras().isEmpty {
                return "No camera found."
            }
            return nil
        }
    }

    var onPostureReading: ((PostureReading) -> Void)?
    var onCalibrationUpdate: ((CalibrationSample) -> Void)?

    // MARK: - Camera State

    private var captureSession: AVCaptureSession?
    private var videoOutput: AVCaptureVideoDataOutput?
    private let captureQueue = DispatchQueue(label: "dorso.camera.capture")
    private let sessionQueue = DispatchQueue(label: "dorso.camera.session")
    private let runtime: Runtime

    var selectedCameraID: String?
    private var isMonitoring = false
    private var lifecycleState: LifecycleState = .stopped

    override init() {
        self.runtime = .live
        super.init()
    }

    init(runtime: Runtime) {
        self.runtime = runtime
        super.init()
    }

    // MARK: - Calibration State

    private var calibrationData: CameraCalibrationData?
    private var intensity: CGFloat = 1.0
    private var deadZone: CGFloat = 0.03

    // MARK: - Detection State

    private var currentNoseY: CGFloat = 0.5
    private var currentFaceWidth: CGFloat = 0.0
    private var noseYAverage = MovingAverage(window: 5)
    private var isCurrentlySlouching = false
    /// Latest frame's measurements, kept on the main thread for calibration reads.
    private var latestCalibrationSample: CameraCalibrationSample?

    // MARK: - Body-Relative Analysis (capture queue only)

    // Reused every frame; Vision requests may be performed repeatedly.
    private let bodyPoseRequest = VNDetectHumanBodyPoseRequest()
    private let faceRequest = VNDetectFaceRectanglesRequest()
    private var analyzer: PostureAnalyzer?
    private var stableSince: TimeInterval?

    // MARK: - Frame Throttling

    private var lastFrameTime: TimeInterval = -.infinity
    /// Sampling interval while posture is moving; set from the detection mode.
    var baseFrameInterval: TimeInterval = 0.25
    /// Set on the capture queue; see `setBatterySaver`.
    private var batterySaver = false
    /// Set on the capture queue; see `setFullSpeed`.
    private var fullSpeedRequested = false

    /// Samples every frame regardless of posture, e.g. to count exercise reps.
    func setFullSpeed(_ enabled: Bool) {
        captureQueue.async { self.fullSpeedRequested = enabled }
    }
    /// The camera in use, so its frame rate can be re-capped when the power source changes.
    private var activeDevice: AVCaptureDevice?

    private func frameInterval(at time: TimeInterval) -> TimeInterval {
        SamplingPolicy.interval(
            base: baseFrameInterval,
            onBattery: batterySaver,
            isAway: isAway,
            needsFullSpeed: !isMonitoring || isCurrentlySlouching || fullSpeedRequested,
            stableFor: stableSince.map { time - $0 }
        )
    }

    /// Halves sampling and the camera's frame rate on battery; full speed on power.
    func setBatterySaver(_ enabled: Bool) {
        captureQueue.async { self.batterySaver = enabled }
        sessionQueue.async {
            guard let device = self.activeDevice else { return }
            CameraFrameAnalysis.capFrameRate(of: device, maxRate: SamplingPolicy.cameraFrameRate(onBattery: enabled))
        }
    }

    // MARK: - Away Detection

    /// Kept for settings compatibility; away is reported either way, since the
    /// camera switches off while away whether or not the screen blurs.
    var blurWhenAway: Bool = false
    /// Seconds since the last keyboard/trackpad input; replaceable for tests.
    var secondsSinceLastInput: () -> TimeInterval = UserActivityObserver.systemSecondsSinceLastInput
    /// Seconds with nobody in view before counting as away.
    static let awayDelay: TimeInterval = 3
    private var noPersonSince: TimeInterval?
    var onAwayStateChange: ((Bool) -> Void)?
    private var isAway = false

    private func cameraAuthorizationStatus() -> AVAuthorizationStatus {
        runtime.authorizationStatus()
    }

    private func requestCameraAccess(_ completion: @escaping (Bool) -> Void) {
        runtime.requestAccess(completion)
    }

    private func startRunningSession(_ session: AVCaptureSession, completion: @escaping (Bool) -> Void) {
        runtime.startRunning(session, completion)
    }

    private func stopRunningSession(_ session: AVCaptureSession) {
        runtime.stopRunning(session)
    }

    // MARK: - Lifecycle

    func start(completion: @escaping (Bool, String?) -> Void) {
        // Idempotent start (prevents double-start during calibration/state transitions)
        if lifecycleState != .stopped {
            completion(true, nil)
            return
        }

        lifecycleState = .starting
        resetFrameState()

        let status = cameraAuthorizationStatus()

        switch status {
        case .authorized:
            setupCamera()
            startSession()
            completion(true, nil)

        case .notDetermined:
            requestCameraAccess { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }

                    // Start request was cancelled while waiting for permission.
                    guard self.lifecycleState == .starting else {
                        completion(true, nil)
                        return
                    }

                    if granted {
                        self.setupCamera()
                        self.startSession()
                        completion(true, nil)
                    } else {
                        self.lifecycleState = .stopped
                        self.isActive = false
                        completion(false, "Camera access denied")
                    }
                }
            }

        case .denied:
            lifecycleState = .stopped
            isActive = false
            completion(false, "Camera access denied. Enable in System Settings > Privacy & Security > Camera.")

        case .restricted:
            lifecycleState = .stopped
            isActive = false
            completion(false, "Camera access is restricted on this device.")

        @unknown default:
            lifecycleState = .stopped
            isActive = false
            completion(false, "Unknown camera authorization status")
        }
    }

    func stop() {
        os_log(.info, log: log, "Stopping camera capture")

        let session = captureSession
        videoOutput?.setSampleBufferDelegate(nil, queue: nil)
        captureSession = nil
        videoOutput = nil

        sessionQueue.async {
            guard let session else { return }
            self.stopRunningSession(session)
        }

        lifecycleState = .stopped
        isActive = false
        isMonitoring = false
        isAway = false
        captureQueue.async {
            self.analyzer?.reset()
            self.stableSince = nil
            self.noPersonSince = nil
        }
        resetFrameState()
    }

    private func resetFrameState() {
        if hasReceivedFrame {
            hasReceivedFrame = false
            onConnectionStateChange?(false)
        }
    }

    private func markFrameReceived(from output: AVCaptureOutput) {
        DispatchQueue.main.async {
            // Ignore frames from a session that was stopped (or replaced by a newer start)
            // while this notification was queued
            guard output === self.videoOutput, !self.hasReceivedFrame else { return }
            self.hasReceivedFrame = true
            self.onConnectionStateChange?(true)
        }
    }

    // MARK: - Calibration

    func getCurrentCalibrationValue() -> CalibrationSample {
        if let latestCalibrationSample {
            return .camera(latestCalibrationSample)
        }
        let faceWidth: CGFloat? = currentFaceWidth > 0 ? currentFaceWidth : nil
        return .camera(CameraCalibrationSample(noseY: currentNoseY, faceWidth: faceWidth))
    }

    func createCalibrationData(from samples: [CalibrationSample]) -> CalibrationData? {
        var yValues: [CGFloat] = []
        var widthValues: [CGFloat] = []
        var metricsByPhase: [CalibrationPhase: [PoseMetrics]] = [:]

        for sample in samples {
            guard case .camera(let cameraSample) = sample else { continue }
            if let metrics = cameraSample.metrics {
                metricsByPhase[cameraSample.phase, default: []].append(metrics)
            }
            // The nose-height range comes from working positions; a deliberate
            // slouch would stretch it and loosen those checks.
            guard cameraSample.phase != .slouch else { continue }
            yValues.append(cameraSample.noseY)
            if let faceWidth = cameraSample.faceWidth {
                widthValues.append(faceWidth)
            }
        }

        guard yValues.count >= 4 else { return nil }

        let maxY = yValues.max() ?? 0.6
        let minY = yValues.min() ?? 0.4
        let avgY = yValues.reduce(0, +) / CGFloat(yValues.count)
        let range = abs(maxY - minY)
        // Use max face width as baseline - this prevents false positives when user's
        // natural resting position is closer to screen than average calibration position
        let neutralWidth = widthValues.max() ?? 0.0

        os_log(
            .info, log: log, "Created calibration: goodY=%.3f, badY=%.3f, range=%.3f, neutralWidth=%.3f (max)", maxY,
            minY, range, neutralWidth)

        let skeleton = SkeletonBaseline.make(
            neutral: metricsByPhase[.sitTall] ?? [],
            looking: metricsByPhase[.lookAt] ?? [],
            slouched: metricsByPhase[.slouch] ?? []
        )
        // Shoulders unseen: only the nose-height checks can run.
        let usableSkeleton = skeleton?.hasShoulders == true ? skeleton : nil

        return CameraCalibrationData(
            goodPostureY: maxY,
            badPostureY: minY,
            neutralY: avgY,
            postureRange: range,
            cameraID: selectedCameraID ?? "",
            neutralFaceWidth: neutralWidth,
            skeleton: usableSkeleton
        )
    }

    // MARK: - Monitoring

    func beginMonitoring(with calibration: CalibrationData, intensity: CGFloat, deadZone: CGFloat) {
        guard let cameraCalibration = calibration as? CameraCalibrationData else {
            os_log(.error, log: log, "Invalid calibration data type")
            return
        }

        self.calibrationData = cameraCalibration
        self.intensity = intensity
        self.deadZone = deadZone
        self.isMonitoring = true
        self.isCurrentlySlouching = false
        self.noseYAverage.reset()
        self.isAway = false

        let skeleton = cameraCalibration.skeleton
        let analyzerDeadZone = Double(deadZone)
        captureQueue.async {
            self.analyzer = skeleton.map { PostureAnalyzer(baseline: $0, deadZone: analyzerDeadZone) }
            self.stableSince = nil
            self.noPersonSince = nil
        }

        os_log(.info, log: log, "Started monitoring with intensity=%.2f, deadZone=%.2f", intensity, deadZone)
    }

    func updateParameters(intensity: CGFloat, deadZone: CGFloat) {
        self.intensity = intensity
        self.deadZone = deadZone
        let analyzerDeadZone = Double(deadZone)
        captureQueue.async { self.analyzer?.deadZone = analyzerDeadZone }
    }

}

extension CameraPostureDetector {
    // MARK: - Camera Management

    func getAvailableCameras() -> [AVCaptureDevice] {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .externalUnknown],
            mediaType: .video,
            position: .unspecified
        )
        return discoverySession.devices
    }

    private func setupCamera() {
        if let sessionFactory = runtime.customSessionFactory {
            captureSession = sessionFactory()
            return
        }

        captureSession = AVCaptureSession()

        // Use vga640x480 instead of cif352x288 for better compatibility with professional cameras
        // The CIF preset can cause pixel format issues on cameras like Elgato capture cards
        guard let session = captureSession else { return }

        session.beginConfiguration()

        // Try vga640x480 first (widely supported), fall back to medium if needed
        if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
            os_log(.info, log: log, "Using VGA 640x480 preset")
        } else if session.canSetSessionPreset(.medium) {
            session.sessionPreset = .medium
            os_log(.info, log: log, "Using medium preset (VGA not available)")
        } else {
            // Last resort - use whatever the default is
            os_log(.error, log: log, "Using default preset (VGA/medium not available)")
        }

        let cameras = getAvailableCameras()
        let camera: AVCaptureDevice?

        if let selectedID = selectedCameraID {
            camera = cameras.first { $0.uniqueID == selectedID }
        } else {
            camera = cameras.first { $0.position == .front } ?? cameras.first
        }

        guard let selectedCamera = camera,
            let input = try? AVCaptureDeviceInput(device: selectedCamera)
        else {
            session.commitConfiguration()
            os_log(.error, log: log, "Failed to create camera input")
            return
        }

        selectedCameraID = selectedCamera.uniqueID
        session.addInput(input)
        sessionQueue.async { self.activeDevice = selectedCamera }
        capFrameRateForPower(selectedCamera)

        videoOutput = AVCaptureVideoDataOutput()
        videoOutput?.alwaysDiscardsLateVideoFrames = true

        // Explicitly set pixel format to 32BGRA for consistent color handling
        // This prevents issues with YUV color space on professional cameras (e.g., Elgato capture cards)
        videoOutput?.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: NSNumber(value: kCVPixelFormatType_32BGRA)
        ]
        os_log(.info, log: log, "Configured camera with 32BGRA pixel format")

        videoOutput?.setSampleBufferDelegate(self, queue: captureQueue)

        if let videoOutput = videoOutput {
            session.addOutput(videoOutput)
        }

        session.commitConfiguration()

        os_log(.info, log: log, "Camera setup complete: %{public}@", selectedCamera.localizedName)
    }

    private func startSession() {
        guard let session = captureSession else {
            isActive = false
            lifecycleState = .stopped
            os_log(.error, log: log, "Camera session missing during start")
            return
        }

        sessionQueue.async { [weak self, session] in
            guard let self else { return }

            let shouldProceed = DispatchQueue.main.sync {
                self.lifecycleState == .starting && self.captureSession === session
            }
            guard shouldProceed else { return }

            self.startRunningSession(session) { didStart in
                DispatchQueue.main.async {
                    // If a stop/new start happened while startRunning was in flight,
                    // shut down this stale session and ignore its result.
                    guard self.lifecycleState == .starting, self.captureSession === session else {
                        if didStart {
                            self.sessionQueue.async {
                                self.stopRunningSession(session)
                            }
                        }
                        return
                    }

                    self.isActive = didStart
                    self.lifecycleState = didStart ? .running : .stopped
                    if didStart {
                        os_log(.info, log: log, "Camera session started")
                    } else {
                        os_log(.error, log: log, "Camera session failed to start")
                    }
                }
            }
        }
    }

    func switchCamera(to cameraID: String) {
        guard let session = captureSession else { return }

        sessionQueue.async {
            let wasRunning = session.isRunning

            if wasRunning {
                self.stopRunningSession(session)
            }

            session.beginConfiguration()

            // Remove existing inputs
            for input in session.inputs {
                session.removeInput(input)
            }

            let cameras = self.getAvailableCameras()
            guard let camera = cameras.first(where: { $0.uniqueID == cameraID }),
                let input = try? AVCaptureDeviceInput(device: camera)
            else {
                session.commitConfiguration()
                os_log(.error, log: log, "Failed to switch to camera: %{public}@", cameraID)
                return
            }

            self.selectedCameraID = cameraID
            session.addInput(input)
            self.activeDevice = camera
            self.capFrameRateForPower(camera)

            session.commitConfiguration()

            if wasRunning {
                self.startRunningSession(session) { _ in }
            }

            os_log(.info, log: log, "Switched to camera: %{public}@", camera.localizedName)
        }
    }

    /// The capture queue owns `batterySaver`; reading it here is a one-off at
    /// camera setup, and setBatterySaver re-caps afterwards if it changes.
    private func capFrameRateForPower(_ device: AVCaptureDevice) {
        let onBattery = captureQueue.sync { batterySaver }
        CameraFrameAnalysis.capFrameRate(of: device, maxRate: SamplingPolicy.cameraFrameRate(onBattery: onBattery))
    }

    // MARK: - Frame Processing

    /// Body pose and face detection share one Vision pass. Previously a frame
    /// with no body ran a second, separate pass for the face, so an empty desk
    /// cost two inferences a frame.
    private func processFrame(_ pixelBuffer: CVPixelBuffer, at time: TimeInterval) {
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([bodyPoseRequest, faceRequest])
        } catch {
            os_log(.error, log: log, "Vision failed: %{public}@", error.localizedDescription)
            return
        }
        let width = Double(CVPixelBufferGetWidth(pixelBuffer))
        let height = Double(CVPixelBufferGetHeight(pixelBuffer))
        let frame = CameraFrameAnalysis.poseFrame(
            bodies: bodyPoseRequest.results ?? [],
            faces: faceRequest.results ?? [],
            aspectRatio: height > 0 ? width / height : 4.0 / 3.0
        )
        handlePose(frame, at: time)
    }

    private func handlePose(_ frame: PoseFrame, at time: TimeInterval) {
        guard frame.isPersonVisible else {
            handleNoPerson(at: time)
            return
        }
        noPersonSince = nil
        if isAway {
            isAway = false
            onAwayStateChange?(false)
        }

        let metrics = PoseMetrics(frame: frame)
        // Shoulders but no face (turned away): someone is here, but nothing to measure.
        guard let noseY = metrics.noseY else { return }
        currentNoseY = CGFloat(noseY)
        let faceWidth = metrics.faceWidth.map { CGFloat($0) }
        if let faceWidth { currentFaceWidth = faceWidth }

        let sample = CameraCalibrationSample(noseY: currentNoseY, faceWidth: faceWidth, metrics: metrics)
        DispatchQueue.main.async {
            self.latestCalibrationSample = sample
            self.onCalibrationUpdate?(.camera(sample))
        }

        guard isMonitoring, let calibration = calibrationData else { return }

        let reading: PostureReading
        if var analyzer, metrics.headHeight != nil {
            let assessment = analyzer.assess(metrics, at: time)
            self.analyzer = analyzer
            isCurrentlySlouching = assessment.isBad
            stableSince = assessment.isStable ? (stableSince ?? time) : nil
            reading = PostureReading(
                timestamp: Date(),
                isBadPosture: assessment.isBad,
                severity: assessment.severity,
                issue: assessment.issue
            )
        } else {
            // No body-relative baseline, or the shoulders are out of view: nose-height checks.
            stableSince = nil
            reading = legacyReading(currentY: currentNoseY, currentFaceWidth: faceWidth ?? 0, calibration: calibration)
        }

        DispatchQueue.main.async {
            self.onPostureReading?(reading)
        }
    }

    /// Away is time-based so it takes the same time at any sampling rate.
    private func handleNoPerson(at time: TimeInterval) {
        stableSince = nil
        // Typing means someone is here, even out of the camera's view.
        guard secondsSinceLastInput() >= Self.awayDelay else {
            noPersonSince = nil
            return
        }
        let since = noPersonSince ?? time
        noPersonSince = since
        if time - since >= Self.awayDelay, !isAway {
            isAway = true
            onAwayStateChange?(true)
        }
    }

    // MARK: - Nose-Height Evaluation (calibrations without a skeleton)

    private func legacyReading(
        currentY: CGFloat,
        currentFaceWidth: CGFloat,
        calibration: CameraCalibrationData
    ) -> PostureReading {
        let reading = CameraFrameAnalysis.noseHeightReading(
            smoothedY: CGFloat(noseYAverage.add(Double(currentY))),
            faceWidth: currentFaceWidth,
            calibration: calibration,
            deadZone: deadZone,
            wasSlouching: isCurrentlySlouching
        )
        isCurrentlySlouching = reading.isBadPosture
        return reading
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

extension CameraPostureDetector: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastFrameTime >= frameInterval(at: now) else { return }
        lastFrameTime = now

        autoreleasepool {
            processFrame(pixelBuffer, at: now)
        }

        // Vision runs synchronously, so position data from this frame is already stored
        markFrameReceived(from: output)
    }
}
