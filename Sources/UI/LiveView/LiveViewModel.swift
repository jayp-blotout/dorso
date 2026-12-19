import AVFoundation
import Combine
import Foundation

/// Live view state. Tracking facts come from the store; pose frames come
/// straight from the camera detector (capture queue) and are throttled here on main.
@MainActor
final class LiveViewModel: ObservableObject {
    @Published private(set) var availability: LiveViewAvailability = .startingCamera
    @Published private(set) var status: LiveStatus = .noPerson
    /// The pose the overlay draws (~15 Hz).
    @Published private(set) var pose: PoseFrame?
    /// The metrics the numbers show (~5 Hz).
    @Published private(set) var metrics: PoseMetrics?
    @Published private(set) var snapshot = TuningSnapshot(
        baseline: nil, limits: [:], samples: [], isEnabled: true, lastResult: nil)
    @Published private(set) var session: AVCaptureSession?
    @Published private(set) var cameraName: String?
    /// 0...1 while a Fine-tune capture runs; nil otherwise.
    @Published private(set) var captureProgress: Double?
    /// A capture problem, shown instead of the last tuning result.
    @Published private(set) var captureNote: String?
    @Published var pausesWarnings: Bool {
        didSet {
            guard pausesWarnings != oldValue else { return }
            appDelegate?.userDefaults.set(pausesWarnings, forKey: SettingsKeys.liveViewPausesWarnings)
            if isStarted && !isSuspended { appDelegate?.setLiveViewWarningSuppression(pausesWarnings) }
        }
    }

    private weak var appDelegate: AppDelegate?
    private var tracking = TrackingFeature.State()
    private var throttle = LiveFrameThrottle()
    private var collector: LiveSampleCollector?
    private var lastFrame: LiveFrame?
    private var hasFrames = false
    private var permission = LiveViewAvailability.CameraPermission.notDetermined
    private var hasCamera = true
    /// What permission and the camera list were last read for.
    private struct DeviceContext: Equatable {
        let appState: AppState
        let source: TrackingSource
        let cameraID: String?
    }
    private var deviceContext: DeviceContext?
    private var isStarted = false
    /// Minimized: warnings and camera speed released, hooks kept.
    private var isSuspended = false
    /// The kind of the last finished capture, for the saved "This is fine" hint.
    private var lastCaptureKind: TuningKind?
    private var cancellables = Set<AnyCancellable>()

    init(appDelegate: AppDelegate) {
        self.appDelegate = appDelegate
        pausesWarnings = appDelegate.userDefaults.object(forKey: SettingsKeys.liveViewPausesWarnings) as? Bool ?? true
    }

    var hasSkeleton: Bool { availability == .live(hasSkeleton: true) }
    var canCapture: Bool { hasSkeleton && collector == nil && lastFrame?.metrics != nil }
    var resultText: String? { captureNote ?? snapshot.lastResult.map(LiveViewCopy.result) }
    var savedHint: String? {
        captureNote == nil ? LiveViewCopy.savedHint(snapshot.lastResult, kind: lastCaptureKind) : nil
    }
    var needsSkeleton: Bool { LiveViewCopy.needsSkeleton(availability, snapshot: snapshot) }
    var suggestsRecalibration: Bool { captureNote == nil && LiveViewCopy.suggestsRecalibration(snapshot.lastResult) }

    func display(_ row: LiveMetric) -> LiveMetricDisplay {
        LiveMetricFormatter.display(row, metrics: hasFrames ? metrics : nil, snapshot: snapshot)
    }

    // MARK: - Lifecycle

    func start() {
        guard !isStarted, let appDelegate else { return }
        isStarted = true
        let detector = appDelegate.cameraDetector
        detector.onLiveFrame = { [weak self] frame in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(frame) } }
        }
        detector.onCaptureSessionChange = { [weak self] session in
            MainActor.assumeIsolated { self?.sessionChanged(session) }
        }
        session = detector.currentCaptureSession
        detector.setLiveView(true)
        appDelegate.clearTuningResult()
        if pausesWarnings { appDelegate.setLiveViewWarningSuppression(true) }
        storeChanged(appDelegate.trackingStore.withState { $0 })
        appDelegate.trackingStore.publisher
            .sink { [weak self] state in self?.storeChanged(state) }
            .store(in: &cancellables)
    }

    /// Releases everything `start` took: hooks, full speed, preview and the warning pause.
    func stop() {
        guard isStarted else { return }
        isStarted = false
        isSuspended = false
        cancellables.removeAll()
        collector = nil
        captureProgress = nil
        session = nil
        guard let appDelegate else { return }
        let detector = appDelegate.cameraDetector
        detector.onLiveFrame = nil
        detector.onCaptureSessionChange = nil
        detector.setLiveView(false)
        appDelegate.setLiveViewWarningSuppression(false)
    }

    /// Minimized: warnings back on and the camera back to its power cap; the window stays.
    func suspend() {
        guard isStarted, !isSuspended, let appDelegate else { return }
        isSuspended = true
        cancelCapture()
        appDelegate.cameraDetector.setLiveView(false)
        appDelegate.setLiveViewWarningSuppression(false)
    }

    /// Restored: re-applies what `start` set, per the checkbox.
    func resume() {
        guard isStarted, isSuspended, let appDelegate else { return }
        isSuspended = false
        appDelegate.cameraDetector.setLiveView(true)
        if pausesWarnings { appDelegate.setLiveViewWarningSuppression(true) }
    }

    // MARK: - Inputs

    func receive(_ frame: LiveFrame) {
        guard isStarted else { return }
        if !hasFrames {
            hasFrames = true
            refreshAvailability()
        }
        if collector != nil { advanceCapture(with: frame) }
        let decision = throttle.decide(at: frame.time)
        if decision.overlay { pose = frame.pose.isPersonVisible ? frame.pose : nil }
        if decision.numbers {
            lastFrame = frame
            metrics = frame.metrics
            status = LiveStatus.resolve(state: tracking, frame: frame)
        }
    }

    private func sessionChanged(_ newSession: AVCaptureSession?) {
        session = newSession
        hasFrames = false
        lastFrame = nil
        pose = nil
        metrics = nil
        throttle.reset()
        cancelCapture()
        refreshAvailability()
    }

    private func storeChanged(_ state: TrackingFeature.State) {
        tracking = state
        if let appDelegate {
            let next = appDelegate.tuningSnapshot(for: state)
            if next != snapshot { snapshot = next }
        }
        let context = DeviceContext(
            appState: state.effectiveAppState, source: state.activeSource, cameraID: state.selectedCameraID)
        if deviceContext != context {
            deviceContext = context
            refreshDevices()
        }
        refreshAvailability()
        let nextStatus = LiveStatus.resolve(state: state, frame: lastFrame)
        if nextStatus != status { status = nextStatus }
    }

    /// Permission and camera list: re-read only when tracking state or the camera changes.
    private func refreshDevices() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: permission = .granted
        case .notDetermined: permission = .notDetermined
        default: permission = .denied
        }
        let cameras = appDelegate?.getAvailableCameras() ?? []
        hasCamera = !cameras.isEmpty
        let selected = cameras.first { $0.uniqueID == tracking.selectedCameraID } ?? cameras.first
        cameraName = selected?.localizedName
    }

    private func refreshAvailability() {
        let next = LiveViewAvailability.resolve(
            state: tracking, permission: permission, hasCamera: hasCamera, hasFrames: hasFrames)
        guard next != availability else { return }
        availability = next
        if !hasSkeleton { cancelCapture() }
    }

    // MARK: - Fine-tune

    func capture(_ kind: TuningKind) {
        guard canCapture else { return }
        captureNote = nil
        lastCaptureKind = nil
        appDelegate?.clearTuningResult()
        collector = LiveSampleCollector(kind: kind)
        captureProgress = 0
    }

    private func advanceCapture(with frame: LiveFrame) {
        guard var collector else { return }
        switch collector.ingest(frame) {
        case .collecting(let progress):
            self.collector = collector
            captureProgress = progress
        case .finished(let median):
            cancelCapture()
            lastCaptureKind = collector.kind
            appDelegate?.captureTuningSample(collector.kind, metrics: median)
        case .lostPerson:
            cancelCapture()
            captureNote = L("live.capture.lostPerson")
        }
    }

    private func cancelCapture() {
        collector = nil
        captureProgress = nil
    }

    func removeSample(_ id: UUID) {
        captureNote = nil
        appDelegate?.removeTuningSample(id: id)
    }

    func resetTuning() {
        captureNote = nil
        appDelegate?.resetTuning()
    }

    func recalibrate() {
        appDelegate?.startCalibration()
    }

    /// The empty state's button.
    func performEmptyAction() {
        guard let appDelegate else { return }
        switch availability {
        case .airPods: Task { await appDelegate.switchTrackingSource(to: .camera) }
        case .permissionDenied: appDelegate.openPrivacySettings()
        case .disabled: Task { await appDelegate.toggleEnabled() }
        case .notCalibrated: appDelegate.startCalibration()
        case .paused(.timed): Task { await appDelegate.resumeFromTimedPause() }
        default: break
        }
    }
}
