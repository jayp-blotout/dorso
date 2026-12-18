import CoreGraphics
import Foundation

// MARK: - Pose Frame

/// Joints and face seen in one camera frame, in Vision's normalized image
/// space (0...1, origin bottom-left). Nil when not seen with confidence.
struct PoseFrame: Equatable {
    var nose: CGPoint?
    var leftEye: CGPoint?
    var rightEye: CGPoint?
    var leftShoulder: CGPoint?
    var rightShoulder: CGPoint?
    var faceBox: CGRect?
    /// Image width / height, so distances are measured in square units.
    var aspectRatio: Double = 4.0 / 3.0

    var isPersonVisible: Bool {
        nose != nil || faceBox != nil || (leftShoulder != nil && rightShoulder != nil)
    }
}

// MARK: - Pose Metrics

/// Body-relative measurements. Each is a ratio of two distances on the body,
/// so moving the camera or tilting the lid shifts the joints together and
/// barely changes it, unlike the absolute nose height the original detector used.
struct PoseMetrics: Equatable {
    /// Nose height above the shoulder line, in shoulder widths. Drops as the head sinks.
    var headHeight: Double?
    /// Eye spacing over shoulder width. Rises as the head moves toward the screen ahead of the shoulders.
    var headForward: Double?
    /// Shoulder-line angle in radians. Changes when leaning on one arm.
    var shoulderTilt: Double?
    /// Nose distance below the eye line, in eye spacings. Rises when looking down.
    var headPitch: Double?
    /// Eye-line angle from level, in radians: large when lying on one side.
    var headRoll: Double?
    /// Absolute nose height in the image: legacy fallback and screen-moved detection.
    var noseY: Double?
    /// Face width in image widths: legacy forward-head fallback.
    var faceWidth: Double?

    init(
        headHeight: Double? = nil,
        headForward: Double? = nil,
        shoulderTilt: Double? = nil,
        headPitch: Double? = nil,
        headRoll: Double? = nil,
        noseY: Double? = nil,
        faceWidth: Double? = nil
    ) {
        self.headHeight = headHeight
        self.headForward = headForward
        self.shoulderTilt = shoulderTilt
        self.headPitch = headPitch
        self.headRoll = headRoll
        self.noseY = noseY
        self.faceWidth = faceWidth
    }

    /// Below this a joint pair is too close to measure from reliably.
    static let minimumSpan = 0.02

    init(frame: PoseFrame) {
        self.init()
        let aspect = frame.aspectRatio
        func square(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * aspect, y: point.y) }

        noseY = frame.nose.map { Double($0.y) } ?? frame.faceBox.map { Double($0.midY) }
        faceWidth = frame.faceBox.map { Double($0.width) }

        let nose = frame.nose.map(square)
        let eyes = Self.leftToRight(frame.leftEye.map(square), frame.rightEye.map(square))
        let eyeSpan = eyes.map { Self.distance($0.0, $0.1) } ?? 0

        if let (left, right) = Self.leftToRight(frame.leftShoulder.map(square), frame.rightShoulder.map(square)) {
            let shoulderSpan = Self.distance(left, right)
            if shoulderSpan > Self.minimumSpan {
                shoulderTilt = atan2(Double(right.y - left.y), Double(right.x - left.x))
                if let nose {
                    headHeight = Self.signedDistance(nose, lineFrom: left, to: right) / shoulderSpan
                }
                if eyeSpan > Self.minimumSpan / 2 {
                    headForward = eyeSpan / shoulderSpan
                }
            }
        }

        if let (left, right) = eyes, eyeSpan > Self.minimumSpan / 2 {
            headRoll = atan2(Double(right.y - left.y), Double(right.x - left.x))
            if let nose {
                headPitch = -Self.signedDistance(nose, lineFrom: left, to: right) / eyeSpan
            }
        }
    }

    /// Orders a pair by image x, so the subject's left/right (mirrored in the
    /// image) never flips a sign.
    private static func leftToRight(_ a: CGPoint?, _ b: CGPoint?) -> (CGPoint, CGPoint)? {
        guard let a, let b else { return nil }
        return a.x <= b.x ? (a, b) : (b, a)
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        hypot(Double(b.x - a.x), Double(b.y - a.y))
    }

    /// Positive when `point` is above the line running left to right.
    private static func signedDistance(_ point: CGPoint, lineFrom a: CGPoint, to b: CGPoint) -> Double {
        let length = distance(a, b)
        guard length > 0 else { return 0 }
        let cross = Double(b.x - a.x) * Double(point.y - a.y) - Double(b.y - a.y) * Double(point.x - a.x)
        return cross / length
    }

    func value(_ metric: PoseMetric) -> Double? {
        switch metric {
        case .headHeight: return headHeight
        case .headForward: return headForward
        case .shoulderTilt: return shoulderTilt
        case .headPitch: return headPitch
        }
    }

    /// Per-metric median, ignoring frames where a metric was not seen.
    static func median(of samples: [PoseMetrics]) -> PoseMetrics {
        func med(_ values: [Double]) -> Double? {
            guard !values.isEmpty else { return nil }
            let sorted = values.sorted()
            let mid = sorted.count / 2
            return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
        }
        return PoseMetrics(
            headHeight: med(samples.compactMap(\.headHeight)),
            headForward: med(samples.compactMap(\.headForward)),
            shoulderTilt: med(samples.compactMap(\.shoulderTilt)),
            headPitch: med(samples.compactMap(\.headPitch)),
            headRoll: med(samples.compactMap(\.headRoll)),
            noseY: med(samples.compactMap(\.noseY)),
            faceWidth: med(samples.compactMap(\.faceWidth))
        )
    }
}

enum PoseMetric: String, CaseIterable, Codable {
    case headHeight, headForward, shoulderTilt, headPitch

    /// Which way is worse: -1 smaller, +1 larger, 0 either way.
    var badDirection: Double {
        switch self {
        case .headHeight: return -1
        case .headForward, .headPitch: return 1
        case .shoulderTilt: return 0
        }
    }

    /// Movement this small is sensor noise, never a spread or a slouch.
    var noiseFloor: Double {
        switch self {
        case .headHeight: return 0.03
        case .headForward: return 0.02
        case .shoulderTilt: return 0.03
        case .headPitch: return 0.05
        }
    }

    /// Distance from natural movement to a full slouch when none was learned.
    var defaultSlouchGap: Double {
        switch self {
        case .headHeight: return 0.15
        case .headForward: return 0.12
        case .shoulderTilt: return 0.12
        case .headPitch: return 0.25
        }
    }
}

// MARK: - Posture Issue

/// What is wrong, so the warning can say how to fix it.
enum PostureIssue: String, Codable, CaseIterable, Equatable {
    /// Head sinking toward the shoulders: the classic slouch.
    case headDropped
    /// Head pushed toward the screen ahead of the shoulders.
    case leaningIn
    /// One shoulder higher than the other, usually leaning on an arm.
    case shouldersUneven
    /// Looking down for a long stretch, usually a screen set too low.
    case lookingDown
    /// Head pitched forward. All AirPods can sense: they cannot see shoulders.
    case headTiltedDown
    /// Warned non-stop from a very different position: the setup likely changed
    /// (another desk, the sofa), so the calibration no longer fits.
    case setupChanged
}

// MARK: - Skeleton Baseline

/// A person's calibrated posture, learned from sitting tall, looking around
/// the screen, and slouching on purpose.
struct SkeletonBaseline: Codable, Equatable {
    struct Band: Codable, Equatable {
        /// Value sitting tall.
        var neutral: Double
        /// How far it naturally moves while looking around the screen.
        var spread: Double
        /// Value while slouching on purpose, when that differed from natural movement.
        var slouched: Double?
    }

    var headHeight: Band?
    var headForward: Band?
    var shoulderTilt: Band?
    var headPitch: Band?
    /// Nose height in the image while calibrating, to notice the screen being moved.
    var neutralNoseY: Double?
    /// How far the head pitched while slouching on purpose.
    var slouchPitchChange: Double?

    func band(_ metric: PoseMetric) -> Band? {
        switch metric {
        case .headHeight: return headHeight
        case .headForward: return headForward
        case .shoulderTilt: return shoulderTilt
        case .headPitch: return headPitch
        }
    }

    /// Whether the shoulders were seen, so the body-relative checks can run.
    var hasShoulders: Bool { headHeight != nil }

    /// Builds a baseline from per-point medians. `neutral` is sitting tall,
    /// `looking` the screen points, `slouched` slouching on purpose.
    static func make(
        neutral: [PoseMetrics],
        looking: [PoseMetrics],
        slouched: [PoseMetrics]
    ) -> SkeletonBaseline? {
        let tall = PoseMetrics.median(of: neutral.isEmpty ? looking : neutral)
        let slouch = slouched.isEmpty ? nil : PoseMetrics.median(of: slouched)

        func band(_ metric: PoseMetric) -> Band? {
            guard let center = tall.value(metric) else { return nil }
            let deviations = looking.compactMap { $0.value(metric) }.map { abs($0 - center) }
            let spread = max(deviations.max() ?? 0, metric.noiseFloor)
            // Head pitch is gaze, not posture: never learned from the slouch.
            var slouchedValue: Double?
            if metric != .headPitch, let value = slouch?.value(metric),
                abs(value - center) > spread + metric.noiseFloor
            {
                slouchedValue = value
            }
            return Band(neutral: center, spread: spread, slouched: slouchedValue)
        }

        var baseline = SkeletonBaseline(
            headHeight: band(.headHeight),
            headForward: band(.headForward),
            shoulderTilt: band(.shoulderTilt),
            headPitch: band(.headPitch),
            neutralNoseY: tall.noseY
        )
        // How far the head pitches in a natural slouch, so slouching is never
        // mistaken for looking down (see PostureAnalyzer).
        if let pitch = baseline.headPitch, let slouchPitch = slouch?.headPitch {
            baseline.slouchPitchChange = max(0, slouchPitch - pitch.neutral)
        }
        guard baseline.headHeight != nil || baseline.headPitch != nil else { return nil }
        return baseline
    }

    /// Whether this slouch was learned or the defaults are being used.
    var learnedSlouch: Bool { headHeight?.slouched != nil || headForward?.slouched != nil }
}

// MARK: - Posture Analyzer

/// Turns a stream of pose metrics into posture assessments against a baseline.
/// Smooths each metric, applies enter/exit hysteresis per check, and works out
/// which problem is the main one.
struct PostureAnalyzer {
    struct Assessment: Equatable {
        var isBad: Bool
        var severity: Double
        var issue: PostureIssue?
        /// Every check is comfortably inside its band: safe to sample slowly.
        var isStable: Bool
    }

    var baseline: SkeletonBaseline
    /// The settings' dead zone (0...0.4); larger tolerates more before warning.
    var deadZone: Double
    var smoothingTime: TimeInterval = 0.4
    /// Looking down only counts once it lasts this long: glancing at notes is fine.
    var lookingDownGrace: TimeInterval = 45
    /// Looking down is a gentle nudge about screen height, never a hard warning.
    var lookingDownMaxSeverity = 0.4
    /// Shoulders or head rotated this far from level (~35°): lying down or on
    /// one side, where desk posture rules don't apply.
    var restingTilt = 0.6
    /// Warned non-stop this long...
    var setupSuspicionTime: TimeInterval = 60
    /// ...from a nose this far (image heights) from where it sat when calibrating.
    var setupShift = 0.15
    /// Personal tuning layered over the base limits; nil means base detection, unchanged.
    var personalLimits: PersonalLimits?

    private var smoothed: [PoseMetric: Double] = [:]
    private var smoothedNoseY: Double?
    private var lastTime: TimeInterval?
    private var badMetrics: Set<PoseMetric> = []
    private var lookingDownSince: TimeInterval?
    private var badSince: TimeInterval?

    static let exitRatio = 0.7
    /// Severity while held bad between the exit and entry thresholds.
    static let heldBadSeverity = 0.01

    init(baseline: SkeletonBaseline, deadZone: Double) {
        self.baseline = baseline
        self.deadZone = deadZone
    }

    mutating func reset() {
        smoothed = [:]
        smoothedNoseY = nil
        lastTime = nil
        badMetrics = []
        lookingDownSince = nil
        badSince = nil
    }

    /// Share of the gap between natural movement and a full slouch that is tolerated.
    var toleratedFraction: Double { min(0.85, max(0.15, 0.2 + deadZone * 1.5)) }

    struct Thresholds: Equatable {
        var direction: Double
        var enter: Double
        var full: Double
    }

    func baseThresholds(for metric: PoseMetric) -> Thresholds? {
        guard let band = baseline.band(metric) else { return nil }
        var gap = metric.defaultSlouchGap
        if let slouched = band.slouched {
            gap = max(abs(slouched - band.neutral) - band.spread, metric.noiseFloor)
        }
        let enter = band.spread + gap * toleratedFraction
        return Thresholds(direction: metric.badDirection, enter: enter, full: band.spread + gap)
    }

    /// How far past neutral, in the bad direction (absolute for two-sided checks).
    func deviation(_ metric: PoseMetric, value: Double) -> Double? {
        guard let band = baseline.band(metric), let limits = thresholds(for: metric) else { return nil }
        let delta = value - band.neutral
        return limits.direction == 0 ? abs(delta) : delta * limits.direction
    }

    mutating func assess(_ metrics: PoseMetrics, at time: TimeInterval) -> Assessment {
        smooth(metrics, at: time)

        // Lying down or on one side: no desk-posture warnings at all.
        if isResting(metrics) {
            badMetrics = []
            lookingDownSince = nil
            badSince = nil
            return Assessment(isBad: false, severity: 0, issue: nil, isStable: false)
        }

        var assessment = evaluate(at: time)
        if assessment.isBad {
            badSince = badSince ?? time
            if let since = badSince, time - since >= setupSuspicionTime, positionHasShifted {
                // Keep the card up but stop warning: blurring for a stale calibration helps no one.
                assessment = Assessment(isBad: true, severity: 0, issue: .setupChanged, isStable: false)
            }
        } else {
            badSince = nil
        }
        return assessment
    }

    private func isResting(_ metrics: PoseMetrics) -> Bool {
        let tilts = [metrics.shoulderTilt, metrics.headRoll].compactMap { $0 }
        return tilts.contains { abs($0) > restingTilt }
    }

    private var positionHasShifted: Bool {
        guard let now = smoothedNoseY, let calibrated = baseline.neutralNoseY else { return false }
        return abs(now - calibrated) > setupShift
    }

    private mutating func evaluate(at time: TimeInterval) -> Assessment {
        var severities: [PoseMetric: Double] = [:]
        var stable = true
        for metric in PoseMetric.allCases {
            guard let value = smoothed[metric], let limits = thresholds(for: metric),
                let deviation = deviation(metric, value: value)
            else {
                badMetrics.remove(metric)
                continue
            }
            let wasBad = badMetrics.contains(metric)
            let isBad = deviation > (wasBad ? limits.enter * Self.exitRatio : limits.enter)
            if isBad {
                badMetrics.insert(metric)
                // Held bad inside the hysteresis band still warns, or the blur would flicker.
                severities[metric] = min(
                    1, max(Self.heldBadSeverity, (deviation - limits.enter) / max(limits.full - limits.enter, 0.001)))
            } else {
                badMetrics.remove(metric)
            }
            if isBad || deviation > limits.enter * 0.5 { stable = false }
        }

        // Looking further down than a natural slouch does means gazing down
        // (notes, phone, a low screen); the nose drop that comes with it is not a slouch.
        let lookingDown = isLookingDown
        if lookingDown {
            severities[.headHeight] = nil
            lookingDownSince = lookingDownSince ?? time
        } else {
            lookingDownSince = nil
        }

        let hardIssues: [(PoseMetric, PostureIssue)] = [
            (.headHeight, .headDropped), (.headForward, .leaningIn), (.shoulderTilt, .shouldersUneven),
        ]
        var worst: (issue: PostureIssue, severity: Double)?
        for (metric, issue) in hardIssues {
            guard let severity = severities[metric] else { continue }
            if severity > (worst?.severity ?? -1) { worst = (issue, severity) }
        }
        if worst == nil, let since = lookingDownSince, time - since >= lookingDownGrace {
            let severity = min(lookingDownMaxSeverity, severities[.headPitch] ?? 0)
            worst = (.lookingDown, severity)
        }

        guard let worst else {
            return Assessment(isBad: false, severity: 0, issue: nil, isStable: stable)
        }
        return Assessment(isBad: true, severity: worst.severity, issue: worst.issue, isStable: false)
    }

    /// Pitch past both its own band and how far a natural slouch pitches.
    private var isLookingDown: Bool {
        guard let pitch = smoothed[.headPitch], let band = baseline.headPitch,
            let limits = thresholds(for: .headPitch)
        else { return false }
        let change = pitch - band.neutral
        let slouchAllowance = (baseline.slouchPitchChange ?? 0) + PoseMetric.headPitch.noiseFloor * 2
        return change > max(limits.enter, slouchAllowance)
    }

    private mutating func smooth(_ metrics: PoseMetrics, at time: TimeInterval) {
        let weight: Double
        if let last = lastTime, time > last {
            weight = 1 - exp(-(time - last) / max(smoothingTime, 0.001))
        } else {
            weight = 1
        }
        lastTime = time
        if let noseY = metrics.noseY {
            smoothedNoseY = smoothedNoseY.map { $0 + (noseY - $0) * weight } ?? noseY
        }
        for metric in PoseMetric.allCases {
            guard let value = metrics.value(metric) else {
                // Not seen this frame: forget it, so a stale value never drives a warning.
                smoothed[metric] = nil
                continue
            }
            if let previous = smoothed[metric] {
                smoothed[metric] = previous + (value - previous) * weight
            } else {
                smoothed[metric] = value
            }
        }
    }
}
