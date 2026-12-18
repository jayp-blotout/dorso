import Foundation

/// Pure derivation of personal limits from raw samples. Base logic untouched.
enum PersonalTuningEngine {
    static let tunable: Set<PoseMetric> = [.headHeight, .headForward, .shoulderTilt]
    /// Margin around a sample, as a share of the metric's noise floor.
    static let marginFraction = 0.5

    static func baseLimits(_ baseline: SkeletonBaseline, deadZone: Double) -> [PoseMetric: BaseLimit] {
        let analyzer = PostureAnalyzer(baseline: baseline, deadZone: deadZone)
        var result: [PoseMetric: BaseLimit] = [:]
        for metric in PoseMetric.allCases {
            guard let band = baseline.band(metric), let base = analyzer.baseThresholds(for: metric) else { continue }
            result[metric] = BaseLimit(
                direction: base.direction, enter: base.enter, full: base.full,
                spread: band.spread, gap: base.full - band.spread, noiseFloor: metric.noiseFloor)
        }
        return result
    }

    /// Nil unless enabled tuning actually moves a limit, so base detection stays bit-for-bit identical.
    static func personalLimits(
        baseline: SkeletonBaseline, deadZone: Double, tuning: PersonalTuning?
    ) -> PersonalLimits? {
        guard let tuning, tuning.isEnabled, !tuning.samples.isEmpty else { return nil }
        let limits = derive(base: baseLimits(baseline, deadZone: deadZone), tuning: tuning, baseline: baseline)
        guard limits.values.contains(where: \.isTuned) else { return nil }
        return PersonalLimits(deadZone: deadZone, limits: limits)
    }

    /// STUB (Builder T): Section C rules over `tuning.samples(matching: baseline)`;
    /// disabled/nil tuning and untuned metrics return `EffectiveLimit(base:)`.
    static func derive(
        base: [PoseMetric: BaseLimit], tuning: PersonalTuning?, baseline: SkeletonBaseline
    ) -> [PoseMetric: EffectiveLimit] {
        base.mapValues { EffectiveLimit(base: $0) }
    }

    /// STUB (Builder T): refusals, conflicts and recalibration suggestions (B §2 + Section C).
    static func evaluate(
        _ capture: TuningCapture, tuning: PersonalTuning?, baseline: SkeletonBaseline
    ) -> TuningEvaluation {
        TuningEvaluation(result: .refused(.indistinguishable), tuning: tuning)
    }
}
