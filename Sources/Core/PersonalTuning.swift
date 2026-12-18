import Foundation

/// What the user said about the posture they held.
enum TuningKind: String, Codable, Equatable {
    /// "Flag as bad": this posture must warn.
    case shouldWarn
    /// "This is fine": this posture must not warn.
    case isFine
}

/// Deviation from the calibrated neutral in each metric's bad direction,
/// exactly as `PostureAnalyzer.deviation` measures it. Named fields, not a
/// dictionary, so a future metric never breaks decoding in older builds.
struct TuningDeviations: Codable, Equatable {
    var headHeight: Double?
    var headForward: Double?
    var shoulderTilt: Double?
    var headPitch: Double?

    subscript(metric: PoseMetric) -> Double? {
        switch metric {
        case .headHeight: return headHeight
        case .headForward: return headForward
        case .shoulderTilt: return shoulderTilt
        case .headPitch: return headPitch
        }
    }
}

extension TuningDeviations {
    init(_ metrics: PoseMetrics, baseline: SkeletonBaseline) {
        self.init()
        func deviation(_ metric: PoseMetric) -> Double? {
            guard let band = baseline.band(metric), let value = metrics.value(metric) else { return nil }
            let delta = value - band.neutral
            return metric.badDirection == 0 ? abs(delta) : delta * metric.badDirection
        }
        headHeight = deviation(.headHeight)
        headForward = deviation(.headForward)
        shoulderTilt = deviation(.shoulderTilt)
        headPitch = deviation(.headPitch)
    }
}

/// One labelled posture. Raw data only: limits are derived from samples each time.
struct TuningSample: Codable, Equatable, Identifiable {
    let id: UUID
    let kind: TuningKind
    let recordedAt: Date
    let deviations: TuningDeviations
    /// The metric this sample moved, for the samples list.
    let metric: PoseMetric?
    let noseY: Double?
    /// The calibration this sample was measured against.
    let baseline: SkeletonBaseline
}

/// Personal tuning for one calibration. Stored in `ProfileData.tuning` and
/// `CameraCalibrationData.tuning`; nil or empty means base detection, unchanged.
struct PersonalTuning: Codable, Equatable {
    var isEnabled = true
    var samples: [TuningSample] = []
    var refusedConflicts = 0

    enum CodingKeys: String, CodingKey {
        case isEnabled, samples, refusedConflicts
    }

    func samples(matching baseline: SkeletonBaseline) -> [TuningSample] {
        samples.filter { $0.baseline == baseline }
    }
}

extension PersonalTuning {
    /// Lenient: a sample this build can't read is dropped, never the whole profile.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = (try? container.decode(Bool.self, forKey: .isEnabled)) ?? true
        refusedConflicts = (try? container.decode(Int.self, forKey: .refusedConflicts)) ?? 0
        let lossy = (try? container.decode([LossyElement<TuningSample>].self, forKey: .samples)) ?? []
        samples = lossy.compactMap(\.value)
    }
}

private struct LossyElement<Element: Decodable>: Decodable {
    let value: Element?

    init(from decoder: Decoder) throws {
        value = try? Element(from: decoder)
    }
}

/// A finished ~1 s capture from the Live view, sent to the reducer.
struct TuningCapture: Equatable {
    let id: UUID
    let kind: TuningKind
    /// Per-metric median of the captured frames (`PoseMetrics.median(of:)`).
    let metrics: PoseMetrics
    let recordedAt: Date
    /// The Tolerance in effect; the store doesn't own it.
    let deadZone: Double
}

enum TuningRefusal: String, Equatable {
    /// "Should warn" looks like natural movement to the camera.
    case indistinguishable
    /// "Should warn" while looking down: head height is ignored then, so it could never warn.
    case lookingDown
    /// No body-relative calibration (or no shoulders in view).
    case noSkeleton
}

enum RecalibrationReason: String, Equatable {
    case baselineStale, setupMoved, differentCalibration, manyConflicts
}

/// Outcome of the last tuning action, shown by the Live view.
enum TuningResult: Equatable {
    /// Stored; `metric`'s limit moved from `old` to `new` (enter thresholds).
    case saved(metric: PoseMetric, old: Double, new: Double, clamped: Bool)
    /// "Should warn" already past the limit. Not stored.
    case alreadyPast(metric: PoseMetric)
    /// "This is fine" already within limits. Not stored.
    case alreadyWithin
    case refused(TuningRefusal)
    /// Can't satisfy both this and an earlier sample. Not stored.
    case conflict(with: UUID)
    /// Not stored; recalibrating is the better fix.
    case recalibrateSuggested(RecalibrationReason)
    case sampleRemoved
    case reset
}

/// A metric's base limits plus what derivation needs (Section C).
struct BaseLimit: Equatable {
    let direction: Double
    let enter: Double
    let full: Double
    let spread: Double
    let gap: Double
    let noiseFloor: Double

    /// Tightest a tuned limit may go: never below natural movement, never looser than base.
    var lowerBound: Double { min(enter, max(spread + noiseFloor, spread / PostureAnalyzer.exitRatio)) }
    /// Loosest a tuned limit may go: base enter at the loosest slider; always ≤ full.
    var upperBound: Double { max(enter, spread + 0.85 * gap) }
}

struct EffectiveLimit: Equatable {
    let enter: Double
    let full: Double
    let isTuned: Bool
    let clamped: Bool
    let conflicted: Bool
}

extension EffectiveLimit {
    init(base: BaseLimit) {
        self.init(enter: base.enter, full: base.full, isTuned: false, clamped: false, conflicted: false)
    }
}

/// Derived limits for one Tolerance value; ignored if the analyzer's deadZone differs.
struct PersonalLimits: Equatable {
    let deadZone: Double
    let limits: [PoseMetric: EffectiveLimit]
}

struct TuningEvaluation: Equatable {
    let result: TuningResult
    /// Tuning to store (unchanged when refused, except counters).
    let tuning: PersonalTuning?
}
