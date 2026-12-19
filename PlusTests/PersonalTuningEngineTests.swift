import Foundation
import Testing

@testable import DorsoCore

@Suite("Personal tuning bounds")
struct PersonalTuningBoundsTests {
    typealias F = TuningFixtures
    typealias Engine = PersonalTuningEngine

    static let deviationsToTry: [Double] = stride(from: -0.3, through: 1.2, by: 0.005).map { $0 }

    private func derived(_ sample: TuningSample, _ baseline: SkeletonBaseline, _ deadZone: Double) -> EffectiveLimit? {
        let tuning = PersonalTuning(samples: [sample])
        let base = Engine.baseLimits(baseline, deadZone: deadZone)
        return Engine.derive(base: base, tuning: tuning, baseline: baseline)[sample.metric ?? .headPitch]
    }

    @Test(arguments: F.sliders)
    func boundsAreOrderedAndNeverPastFull(deadZone: Double) {
        for (name, baseline) in F.all {
            for metric in Engine.tunableOrder {
                let base = F.base(baseline, deadZone, metric)
                #expect(base.lowerBound <= base.enter, "\(name) \(metric)")
                #expect(base.enter <= base.upperBound, "\(name) \(metric)")
                #expect(base.upperBound <= base.full, "\(name) \(metric)")
            }
        }
    }

    @Test(arguments: F.sliders)
    func shouldWarnOnlyTightensWithinBounds(deadZone: Double) {
        for (name, baseline) in F.all {
            for metric in Engine.tunableOrder {
                let base = F.base(baseline, deadZone, metric)
                for deviation in Self.deviationsToTry {
                    let sample = F.sample(.shouldWarn, metric, deviation, baseline: baseline)
                    guard let limit = derived(sample, baseline, deadZone) else {
                        Issue.record("missing \(metric)")
                        continue
                    }
                    #expect(limit.enter <= base.enter, "\(name) \(metric) \(deviation)")
                    #expect(limit.enter >= base.lowerBound, "\(name) \(metric) \(deviation)")
                    // Exit stays above natural movement unless base itself was already tighter.
                    #expect(limit.enter >= min(base.enter, base.spread / PostureAnalyzer.exitRatio))
                    #expect(limit.enter >= min(base.enter, base.spread + base.noiseFloor))
                    #expect(abs((limit.full - limit.enter) - (base.full - base.enter)) < 1e-12)
                    #expect(limit.isTuned == (limit.enter != base.enter))
                    #expect(!limit.conflicted)
                }
            }
        }
    }

    @Test(arguments: F.sliders)
    func fineOnlyLoosensWithinBounds(deadZone: Double) {
        for (name, baseline) in F.all {
            for metric in Engine.tunableOrder {
                let base = F.base(baseline, deadZone, metric)
                for deviation in Self.deviationsToTry {
                    let sample = F.sample(.isFine, metric, deviation, baseline: baseline)
                    guard let limit = derived(sample, baseline, deadZone) else { continue }
                    #expect(limit.enter >= base.enter, "\(name) \(metric) \(deviation)")
                    #expect(limit.enter <= base.upperBound, "\(name) \(metric) \(deviation)")
                    #expect(limit.enter <= base.full)
                    if deviation + Engine.margin(metric) <= base.enter { #expect(limit == EffectiveLimit(base: base)) }
                }
            }
        }
    }

    @Test(arguments: F.sliders)
    func extremesClampToTheBounds(deadZone: Double) {
        for (_, baseline) in F.all {
            for metric in Engine.tunableOrder {
                let base = F.base(baseline, deadZone, metric)
                let loose = derived(F.sample(.isFine, metric, 10, baseline: baseline), baseline, deadZone)
                #expect(loose?.enter == base.upperBound)
                #expect(loose?.clamped == true)
                let strict = derived(F.sample(.shouldWarn, metric, 0, baseline: baseline), baseline, deadZone)
                #expect(strict?.enter == base.lowerBound)
                #expect(strict?.clamped == true)
            }
        }
    }

    @Test func worksOnTheDefaultTolerance() {
        // Section B's worked example at deadZone 0.2: should-warn at 0.085 → 0.070.
        let limit = derived(F.sample(.shouldWarn, .headHeight, 0.085, baseline: F.standard), F.standard, 0.2)
        #expect(abs((limit?.enter ?? 0) - 0.07) < 1e-9)
        #expect(abs((limit?.full ?? 0) - 0.145) < 1e-9)
        #expect(limit?.isTuned == true)
    }

    @Test func conflictingStoredSamplesFallBackToBase() {
        let tuning = PersonalTuning(samples: [
            F.sample(.shouldWarn, .headHeight, 0.07, baseline: F.standard),
            F.sample(.isFine, .headHeight, 0.08, baseline: F.standard),
        ])
        let base = Engine.baseLimits(F.standard, deadZone: 0.25)
        let limit = Engine.derive(base: base, tuning: tuning, baseline: F.standard)[.headHeight]
        #expect(limit?.conflicted == true)
        #expect(limit?.enter == base[.headHeight]?.enter)
        #expect(Engine.personalLimits(baseline: F.standard, deadZone: 0.25, tuning: tuning) == nil)
    }
}

@Suite("Personal tuning evaluation")
struct PersonalTuningEvaluationTests {
    typealias F = TuningFixtures
    typealias Engine = PersonalTuningEngine

    private func evaluate(
        _ kind: TuningKind, _ pose: PoseMetrics, tuning: PersonalTuning? = nil, baseline: SkeletonBaseline = F.standard,
        deadZone: Double = 0.25, id: Int = 1
    ) -> TuningEvaluation {
        Engine.evaluate(F.capture(kind, pose, deadZone: deadZone, id: id), tuning: tuning, baseline: baseline)
    }

    @Test func shouldWarnTightensItsMetric() {
        let result = evaluate(.shouldWarn, F.pose(drop: 0.09))
        let base = F.base(F.standard, 0.25, .headHeight)
        guard case .saved(.headHeight, let old, let new, false) = result.result else {
            Issue.record("unexpected \(result.result)")
            return
        }
        #expect(old == base.enter)
        #expect(abs(new - 0.075) < 1e-9)
        #expect(result.tuning?.samples.map(\.id) == [F.uuid(1)])
        #expect(result.tuning?.samples.first?.metric == .headHeight)
    }

    @Test func shouldWarnPicksTheMetricFurthestTowardItsLimit() {
        let result = evaluate(.shouldWarn, F.pose(drop: 0.07, forward: 0.08))
        guard case .saved(let metric, _, _, _) = result.result else {
            Issue.record("not saved: \(result.result)")
            return
        }
        #expect(metric == .headForward)
    }

    @Test func fineLoosensEveryMetricItExceeds() {
        let result = evaluate(.isFine, F.pose(drop: 0.13))
        guard case .saved(.headHeight, let old, let new, false) = result.result else {
            Issue.record("unexpected \(result.result)")
            return
        }
        #expect(new > old)
        #expect(abs(new - 0.145) < 1e-9)
    }

    @Test func alreadyPastAndAlreadyWithinStoreNothing() {
        let past = evaluate(.shouldWarn, F.pose(drop: 0.2))
        #expect(past.result == .alreadyPast(metric: .headHeight))
        #expect(past.tuning == nil)
        let within = evaluate(.isFine, F.pose(drop: 0.02))
        #expect(within.result == .alreadyWithin)
        #expect(within.tuning == nil)
    }

    @Test func indistinguishableShouldWarnIsRefused() {
        let result = evaluate(.shouldWarn, F.pose(drop: 0.05, forward: 0.03, tilt: 0.05))
        #expect(result.result == .refused(.indistinguishable))
        #expect(result.tuning == nil)
    }

    @Test func shouldWarnWhileLookingDownIsRefused() {
        for (_, baseline) in F.all {
            let result = evaluate(.shouldWarn, F.pose(drop: 0.09, pitch: 0.4), baseline: baseline)
            #expect(result.result == .refused(.lookingDown))
        }
    }

    @Test func noShouldersIsRefused() {
        var baseline = F.standard
        baseline.headHeight = nil
        #expect(evaluate(.shouldWarn, F.pose(drop: 0.09), baseline: baseline).result == .refused(.noSkeleton))
    }

    @Test func conflictIsRefusedAndCounted() {
        let first = evaluate(.shouldWarn, F.pose(drop: 0.09))
        let second = evaluate(.isFine, F.pose(drop: 0.1), tuning: first.tuning, id: 2)
        #expect(second.result == .conflict(with: F.uuid(1)))
        #expect(second.tuning?.samples.count == 1)
        #expect(second.tuning?.refusedConflicts == 1)
        // The other way round: should-warn below an earlier fine floor.
        let fine = evaluate(.isFine, F.pose(drop: 0.13))
        let warn = evaluate(.shouldWarn, F.pose(drop: 0.1), tuning: fine.tuning, id: 2)
        #expect(warn.result == .conflict(with: F.uuid(1)))
    }

    @Test func fineConflictsOnAMetricItDoesNotRaise() {
        // headForward warn clamps its ceiling to the lower bound; the fine floor on it still meets that ceiling.
        let warn = evaluate(.shouldWarn, F.pose(forward: 0.045), deadZone: 0.03)
        let fine = evaluate(.isFine, F.pose(drop: 0.08, forward: 0.025), tuning: warn.tuning, deadZone: 0.03, id: 2)
        #expect(fine.result == .conflict(with: F.uuid(1)))
        #expect(fine.tuning?.samples.count == 1)
        #expect(fine.tuning?.refusedConflicts == 1)
    }

    @Test func fineWhileLookingDownIsRefused() {
        let result = evaluate(.isFine, F.pose(drop: 0.1, pitch: 0.4))
        #expect(result.result == .refused(.lookingDown))
        #expect(result.tuning == nil)
    }

    @Test func storingASampleClearsRefusedConflicts() {
        let tuning = PersonalTuning(refusedConflicts: 1)
        let result = evaluate(.shouldWarn, F.pose(drop: 0.09), tuning: tuning)
        #expect(result.tuning?.refusedConflicts == 0)
    }

    @Test func manyConflictsSuggestsRecalibrating() {
        let tuning = PersonalTuning(refusedConflicts: 2)
        #expect(
            evaluate(.shouldWarn, F.pose(drop: 0.09), tuning: tuning).result == .recalibrateSuggested(.manyConflicts))
        let clamped = PersonalTuning(
            samples: (1...3).map { _ in F.sample(.isFine, .headHeight, 5, baseline: F.standard) })
        let result = evaluate(.isFine, F.pose(forward: 0.09), tuning: clamped)
        #expect(result.result == .recalibrateSuggested(.manyConflicts))
        #expect(result.tuning == clamped)
    }

    @Test func movedSetupSuggestsRecalibrating() {
        for kind in [TuningKind.shouldWarn, .isFine] {
            #expect(evaluate(kind, F.pose(noseY: 0.8)).result == .recalibrateSuggested(.setupMoved))
            #expect(evaluate(kind, F.pose(noseY: 0.4)).result == .recalibrateSuggested(.setupMoved))
        }
        // A real slouch that also moved the nose is judged as a posture.
        let slouch = evaluate(.shouldWarn, F.pose(drop: 0.09, noseY: 0.8))
        guard case .saved = slouch.result else {
            Issue.record("unexpected \(slouch.result)")
            return
        }
    }

    @Test func fineFarPastTwoLimitsSuggestsRecalibrating() {
        let result = evaluate(.isFine, F.pose(drop: 0.3, forward: 0.3))
        #expect(result.result == .recalibrateSuggested(.baselineStale))
        #expect(result.tuning == nil)
    }

    @Test func samplesFromAnotherCalibrationSuggestRecalibrating() {
        let tuning = PersonalTuning(samples: [F.sample(.isFine, .headHeight, 0.1, baseline: F.learned)])
        let result = evaluate(.shouldWarn, F.pose(drop: 0.09), tuning: tuning)
        #expect(result.result == .recalibrateSuggested(.differentCalibration))
        #expect(result.tuning == tuning)
    }

    @Test func lookingDownMirrorsTheAnalyzer() {
        for (name, baseline) in F.all {
            for deadZone in F.sliders {
                let base = Engine.baseLimits(baseline, deadZone: deadZone)[.headPitch]
                for pitch in stride(from: 0.0, through: 0.6, by: 0.0125) {
                    var analyzer = PostureAnalyzer(baseline: baseline, deadZone: deadZone)
                    analyzer.lookingDownGrace = 0
                    var assessment: PostureAnalyzer.Assessment?
                    for frame in 0..<10 { assessment = analyzer.assess(F.pose(pitch: pitch), at: Double(frame) * 0.1) }
                    let deviation = TuningDeviations(F.pose(pitch: pitch), baseline: baseline).headPitch
                    let engine = Engine.isLookingDown(pitchDeviation: deviation, baseline: baseline, base: base)
                    #expect((assessment?.issue == .lookingDown) == engine, "\(name) \(deadZone) \(pitch)")
                }
            }
        }
    }
}
