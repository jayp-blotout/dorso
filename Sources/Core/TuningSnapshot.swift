import Foundation

/// Everything the Live view shows about tuning, derived from store state.
struct TuningSnapshot: Equatable {
    var baseline: SkeletonBaseline?
    /// Effective limits (enter = the bar's limit), keyed by metric; headPitch is always base.
    var limits: [PoseMetric: EffectiveLimit]
    var samples: [TuningSample]
    var isEnabled: Bool
    var lastResult: TuningResult?

    var hasSkeleton: Bool { baseline != nil }

    func isTuned(_ metric: PoseMetric) -> Bool { limits[metric]?.isTuned ?? false }

    /// Current deviation for the bar, measured like the analyzer.
    func deviations(of metrics: PoseMetrics) -> TuningDeviations? {
        baseline.map { TuningDeviations(metrics, baseline: $0) }
    }

    static func make(state: TrackingFeature.State, deadZone: Double) -> TuningSnapshot {
        let baseline = state.cameraCalibration?.skeleton
        let tuning = state.tuning
        let limits =
            baseline.map {
                PersonalTuningEngine.derive(
                    base: PersonalTuningEngine.baseLimits($0, deadZone: deadZone), tuning: tuning, baseline: $0)
            } ?? [:]
        return TuningSnapshot(
            baseline: baseline, limits: limits, samples: tuning?.samples ?? [],
            isEnabled: tuning?.isEnabled ?? true, lastResult: state.lastTuningResult)
    }
}
