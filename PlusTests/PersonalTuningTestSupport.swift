import Foundation

@testable import DorsoCore

/// Baselines, poses and samples shared by the personal tuning tests.
enum TuningFixtures {
    /// The Tolerance slider's values (SettingsWindow.swift).
    static let sliders: [Double] = [0, 0.08, 0.15, 0.25, 0.40]

    static let neutralNoseY = 0.6

    static func baseline(
        headHeightSlouched: Double? = nil, headForwardSlouched: Double? = nil, slouchPitchChange: Double? = nil
    ) -> SkeletonBaseline {
        SkeletonBaseline(
            headHeight: .init(neutral: 0.75, spread: 0.03, slouched: headHeightSlouched),
            headForward: .init(neutral: 0.25, spread: 0.02, slouched: headForwardSlouched),
            shoulderTilt: .init(neutral: 0, spread: 0.03, slouched: nil),
            headPitch: .init(neutral: 0.5, spread: 0.05, slouched: nil),
            neutralNoseY: neutralNoseY,
            slouchPitchChange: slouchPitchChange)
    }

    /// No slouch learned: default gaps.
    static let standard = baseline()
    /// A learned slouch close to natural movement: small gaps (0.035 / 0.04).
    static let learned = baseline(headHeightSlouched: 0.685, headForwardSlouched: 0.31, slouchPitchChange: 0.12)
    /// The smallest gap a learned slouch can give on head height.
    static let tiny = baseline(headHeightSlouched: 0.6899)
    static let all: [(name: String, baseline: SkeletonBaseline)] = [
        ("standard", standard), ("learned", learned), ("tiny", tiny),
    ]

    /// Metrics as deviations from the fixtures' neutral, each in its bad direction.
    static func pose(
        drop: Double = 0, forward: Double = 0, tilt: Double = 0, pitch: Double = 0, roll: Double = 0,
        noseY: Double? = neutralNoseY
    ) -> PoseMetrics {
        PoseMetrics(
            headHeight: 0.75 - drop, headForward: 0.25 + forward, shoulderTilt: tilt, headPitch: 0.5 + pitch,
            headRoll: roll, noseY: noseY)
    }

    static func deviations(_ metric: PoseMetric, _ value: Double) -> TuningDeviations {
        var deviations = TuningDeviations()
        switch metric {
        case .headHeight: deviations.headHeight = value
        case .headForward: deviations.headForward = value
        case .shoulderTilt: deviations.shoulderTilt = value
        case .headPitch: deviations.headPitch = value
        }
        return deviations
    }

    static func sample(
        _ kind: TuningKind, _ metric: PoseMetric, _ deviation: Double, baseline: SkeletonBaseline,
        id: UUID = UUID()
    ) -> TuningSample {
        TuningSample(
            id: id, kind: kind, recordedAt: Date(timeIntervalSince1970: 0),
            deviations: deviations(metric, deviation), metric: metric, noseY: neutralNoseY, baseline: baseline)
    }

    static func capture(_ kind: TuningKind, _ metrics: PoseMetrics, deadZone: Double, id: Int = 1) -> TuningCapture {
        TuningCapture(
            id: uuid(id), kind: kind, metrics: metrics, recordedAt: Date(timeIntervalSince1970: Double(id)),
            deadZone: deadZone)
    }

    static func uuid(_ index: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index)) ?? UUID()
    }

    static func base(_ baseline: SkeletonBaseline, _ deadZone: Double, _ metric: PoseMetric) -> BaseLimit {
        PersonalTuningEngine.baseLimits(baseline, deadZone: deadZone)[metric]
            ?? BaseLimit(direction: 0, enter: 0, full: 0, spread: 0, gap: 0, noiseFloor: 0)
    }
}
