import Foundation

extension PostureAnalyzer {
    /// Base limits, replaced by personal limits only for tunable, tuned,
    /// non-conflicted metrics derived for the current dead zone.
    func thresholds(for metric: PoseMetric) -> Thresholds? {
        guard let base = baseThresholds(for: metric) else { return nil }
        guard PersonalTuningEngine.tunable.contains(metric), let personal = personalLimits,
            personal.deadZone == deadZone, let limit = personal.limits[metric], limit.isTuned, !limit.conflicted
        else { return base }
        return Thresholds(direction: base.direction, enter: limit.enter, full: limit.full)
    }

    mutating func retune(deadZone: Double, tuning: PersonalTuning?) {
        self.deadZone = deadZone
        personalLimits = PersonalTuningEngine.personalLimits(baseline: baseline, deadZone: deadZone, tuning: tuning)
    }
}
