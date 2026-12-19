import Foundation

/// Pure derivation of personal limits from raw samples. Base logic untouched.
enum PersonalTuningEngine {
    static let tunable: Set<PoseMetric> = [.headHeight, .headForward, .shoulderTilt]
    /// Tunable metrics in a fixed order, so ties always resolve the same way.
    static let tunableOrder: [PoseMetric] = PoseMetric.allCases.filter { tunable.contains($0) }
    /// Margin around a sample, as a share of the metric's noise floor.
    static let marginFraction = 0.5
    /// Nose this far (image heights) from calibration: the camera or screen moved.
    static let setupShift = 0.15
    /// Refused conflicts before recalibrating is suggested instead.
    static let maxRefusedConflicts = 2
    /// Stored samples pushed against the bounds before recalibrating is suggested.
    static let maxClampedSamples = 3
    /// A "fine" posture past the loosest bound on this many metrics: the calibration is stale.
    static let staleMetricCount = 2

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

    /// Section C over `tuning.samples(matching: baseline)`; disabled/nil tuning and
    /// untuned or non-tunable metrics return `EffectiveLimit(base:)`.
    static func derive(
        base: [PoseMetric: BaseLimit], tuning: PersonalTuning?, baseline: SkeletonBaseline
    ) -> [PoseMetric: EffectiveLimit] {
        guard let tuning, tuning.isEnabled else { return base.mapValues { EffectiveLimit(base: $0) } }
        let samples = tuning.samples(matching: baseline)
        var result: [PoseMetric: EffectiveLimit] = [:]
        for (metric, limit) in base {
            result[metric] =
                tunable.contains(metric)
                ? effective(limit, metric: metric, samples: samples) : EffectiveLimit(base: limit)
        }
        return result
    }

    static func margin(_ metric: PoseMetric) -> Double { metric.noiseFloor * marginFraction }

    /// Lowest ceiling set by "should warn" samples that moved this metric.
    static func ceiling(_ metric: PoseMetric, in samples: [TuningSample]) -> Double? {
        samples.filter { $0.kind == .shouldWarn && $0.metric == metric }
            .compactMap { $0.deviations[metric].map { $0 - margin(metric) } }
            .min()
    }

    /// Highest floor set by "this is fine" samples.
    static func floor(_ metric: PoseMetric, in samples: [TuningSample]) -> Double? {
        samples.filter { $0.kind == .isFine }
            .compactMap { $0.deviations[metric].map { $0 + margin(metric) } }
            .max()
    }

    static func effective(_ base: BaseLimit, metric: PoseMetric, samples: [TuningSample]) -> EffectiveLimit {
        let ceiling = ceiling(metric, in: samples)
        let floor = floor(metric, in: samples)
        if ceiling == nil, floor == nil { return EffectiveLimit(base: base) }
        if let ceiling, let floor, floor >= ceiling {
            return EffectiveLimit(enter: base.enter, full: base.full, isTuned: false, clamped: false, conflicted: true)
        }
        let tightened = min(base.enter, ceiling ?? base.enter)
        let unclamped = floor.map { max(tightened, $0) } ?? tightened
        let enter = min(max(unclamped, base.lowerBound), base.upperBound)
        let clamped = enter != unclamped
        guard enter != base.enter else {
            return EffectiveLimit(
                enter: base.enter, full: base.full, isTuned: false, clamped: clamped, conflicted: false)
        }
        return EffectiveLimit(
            enter: enter, full: enter + (base.full - base.enter), isTuned: true, clamped: clamped, conflicted: false)
    }

    /// Mirrors `PostureAnalyzer.isLookingDown` exactly, for an unsmoothed sample.
    static func isLookingDown(pitchDeviation: Double?, baseline: SkeletonBaseline, base: BaseLimit?) -> Bool {
        guard let change = pitchDeviation, let base else { return false }
        let slouchAllowance = (baseline.slouchPitchChange ?? 0) + PoseMetric.headPitch.noiseFloor * 2
        return change > max(base.enter, slouchAllowance)
    }

    /// Refusals, conflicts and recalibration suggestions (Section B §2 + Section C).
    static func evaluate(
        _ capture: TuningCapture, tuning: PersonalTuning?, baseline: SkeletonBaseline
    ) -> TuningEvaluation {
        guard baseline.hasShoulders else { return TuningEvaluation(result: .refused(.noSkeleton), tuning: tuning) }
        return TuningEvaluator(
            capture: capture, original: tuning, tuning: tuning ?? PersonalTuning(), baseline: baseline,
            base: baseLimits(baseline, deadZone: capture.deadZone),
            deviations: TuningDeviations(capture.metrics, baseline: baseline)
        ).run()
    }
}

/// One capture judged against the stored tuning.
private struct TuningEvaluator {
    typealias Engine = PersonalTuningEngine

    let capture: TuningCapture
    let original: PersonalTuning?
    let tuning: PersonalTuning
    let baseline: SkeletonBaseline
    let base: [PoseMetric: BaseLimit]
    let deviations: TuningDeviations

    func run() -> TuningEvaluation {
        if let reason = recalibrationReason() { return unchanged(.recalibrateSuggested(reason)) }
        switch capture.kind {
        case .shouldWarn: return warn()
        case .isFine: return fine()
        }
    }

    // MARK: - Recalibration

    private func recalibrationReason() -> RecalibrationReason? {
        if tuning.samples.contains(where: { $0.baseline != baseline }) { return .differentCalibration }
        let clamped = tuning.samples.filter(isClamped).count
        if tuning.refusedConflicts >= Engine.maxRefusedConflicts || clamped >= Engine.maxClampedSamples {
            return .manyConflicts
        }
        if setupMoved { return .setupMoved }
        if capture.kind == .isFine, isStale { return .baselineStale }
        return nil
    }

    /// The nose moved but the body-relative metrics didn't: the camera moved, not the posture.
    private var setupMoved: Bool {
        guard let noseY = capture.metrics.noseY, let neutral = baseline.neutralNoseY,
            abs(noseY - neutral) > Engine.setupShift
        else { return false }
        return Engine.tunableOrder.allSatisfy { metric in
            guard let deviation = deviations[metric], let limit = base[metric] else { return true }
            return deviation <= limit.spread + limit.noiseFloor
        }
    }

    private var isStale: Bool {
        let beyond = Engine.tunableOrder.filter { metric in
            guard let deviation = deviations[metric], let limit = base[metric] else { return false }
            return deviation > limit.upperBound
        }
        return beyond.count >= Engine.staleMetricCount
    }

    /// The sample on its own falls outside the bounds.
    private func isClamped(_ sample: TuningSample) -> Bool {
        switch sample.kind {
        case .shouldWarn:
            guard let metric = sample.metric, let deviation = sample.deviations[metric], let limit = base[metric]
            else { return false }
            return deviation - Engine.margin(metric) < limit.lowerBound
        case .isFine:
            return Engine.tunableOrder.contains { metric in
                guard let deviation = sample.deviations[metric], let limit = base[metric] else { return false }
                return deviation + Engine.margin(metric) > limit.upperBound
            }
        }
    }

    // MARK: - Should warn

    private func warn() -> TuningEvaluation {
        if Engine.isLookingDown(pitchDeviation: deviations.headPitch, baseline: baseline, base: base[.headPitch]) {
            return unchanged(.refused(.lookingDown))
        }
        let candidates = Engine.tunableOrder.compactMap { metric -> (PoseMetric, Double, Double)? in
            guard let deviation = deviations[metric], let limit = base[metric],
                deviation > limit.spread + limit.noiseFloor
            else { return nil }
            return (metric, deviation, deviation / limit.enter)
        }
        guard let (metric, deviation, _) = candidates.max(by: { $0.2 < $1.2 }) else {
            return unchanged(.refused(.indistinguishable))
        }
        if let limit = limits(tuning)[metric], deviation >= limit.enter {
            return unchanged(.alreadyPast(metric: metric))
        }
        let ceiling = deviation - Engine.margin(metric)
        let blocking = tuning.samples(matching: baseline).first { sample in
            sample.kind == .isFine && (sample.deviations[metric].map { $0 + Engine.margin(metric) } ?? -1) >= ceiling
        }
        if let blocking { return conflict(with: blocking.id) }
        return store(metric)
    }

    // MARK: - This is fine

    private func fine() -> TuningEvaluation {
        if Engine.isLookingDown(pitchDeviation: deviations.headPitch, baseline: baseline, base: base[.headPitch]) {
            return unchanged(.refused(.lookingDown))
        }
        let current = limits(tuning)
        let raised = Engine.tunableOrder.compactMap { metric -> (PoseMetric, Double)? in
            guard let deviation = deviations[metric], let limit = current[metric] else { return nil }
            let floor = deviation + Engine.margin(metric)
            return floor > limit.enter ? (metric, floor) : nil
        }
        let ratios = raised.compactMap { item in base[item.0].map { (item.0, item.1 / $0.enter) } }
        guard let (metric, _) = ratios.max(by: { $0.1 < $1.1 }) else { return unchanged(.alreadyWithin) }
        let samples = tuning.samples(matching: baseline)
        // Every metric's floor counts, not just the raised ones: derive marks any floor ≥ ceiling conflicted.
        for metric in Engine.tunableOrder {
            guard let floor = deviations[metric].map({ $0 + Engine.margin(metric) }) else { continue }
            let blocking = samples.first { sample in
                sample.kind == .shouldWarn && sample.metric == metric
                    && (sample.deviations[metric].map { $0 - Engine.margin(metric) } ?? .infinity) <= floor
            }
            if let blocking { return conflict(with: blocking.id) }
        }
        return store(metric)
    }

    // MARK: - Outcomes

    /// Limits as they apply once enabled, so a disabled tuning still reports what it would do.
    private func limits(_ tuning: PersonalTuning) -> [PoseMetric: EffectiveLimit] {
        var active = tuning
        active.isEnabled = true
        return Engine.derive(base: base, tuning: active, baseline: baseline)
    }

    private func store(_ metric: PoseMetric) -> TuningEvaluation {
        var updated = tuning
        updated.refusedConflicts = 0
        updated.samples.append(
            TuningSample(
                id: capture.id, kind: capture.kind, recordedAt: capture.recordedAt, deviations: deviations,
                metric: metric, noseY: capture.metrics.noseY, baseline: baseline))
        let old = limits(tuning)[metric]?.enter ?? 0
        let new = limits(updated)[metric]
        return TuningEvaluation(
            result: .saved(metric: metric, old: old, new: new?.enter ?? old, clamped: new?.clamped ?? false),
            tuning: updated)
    }

    private func conflict(with id: UUID) -> TuningEvaluation {
        var updated = tuning
        updated.refusedConflicts += 1
        return TuningEvaluation(result: .conflict(with: id), tuning: updated)
    }

    private func unchanged(_ result: TuningResult) -> TuningEvaluation {
        TuningEvaluation(result: result, tuning: original)
    }
}
