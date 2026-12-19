import Foundation
import Testing

@testable import DorsoCore

/// Base detection must be bit-for-bit unchanged whenever tuning doesn't apply.
@Suite("Personal tuning identity")
struct PersonalTuningIdentityTests {
    typealias F = TuningFixtures

    /// Slouch, hysteresis in and out, lean, uneven shoulders, looking down,
    /// setup moved, resting, missing joints and jitter: ~700 frames at 10 fps.
    static let stream: [PoseMetrics] = {
        var frames: [PoseMetrics] = []
        func hold(_ pose: PoseMetrics, _ count: Int) { frames += Array(repeating: pose, count: count) }
        hold(F.pose(), 50)
        hold(F.pose(drop: 0.2), 60)
        for drop in [0.12, 0.09, 0.07, 0.05, 0.04, 0.03] { hold(F.pose(drop: drop), 25) }
        hold(F.pose(), 40)
        for drop in [0.05, 0.07, 0.09, 0.12] { hold(F.pose(drop: drop), 20) }
        hold(F.pose(forward: 0.1), 50)
        hold(F.pose(forward: 0.05), 30)
        hold(F.pose(tilt: 0.1), 40)
        hold(F.pose(tilt: -0.07), 30)
        hold(F.pose(drop: 0.1, pitch: 0.4), 80)
        hold(F.pose(drop: 0.2, noseY: 0.85), 100)
        hold(F.pose(tilt: 0.8), 30)
        hold(F.pose(roll: 0.9), 20)
        hold(PoseMetrics(noseY: 0.6), 10)
        var seed: UInt64 = 42
        func noise() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 33) / Double(UInt32.max) - 0.5
        }
        for _ in 0..<120 {
            frames.append(
                F.pose(drop: 0.08 + noise() * 0.16, forward: noise() * 0.12, tilt: noise() * 0.2, pitch: noise() * 0.3))
        }
        return frames
    }()

    static func run(_ analyzer: PostureAnalyzer) -> [PostureAnalyzer.Assessment] {
        var analyzer = analyzer
        analyzer.lookingDownGrace = 3
        analyzer.setupSuspicionTime = 5
        return stream.enumerated().map { index, metrics in analyzer.assess(metrics, at: Double(index) * 0.1) }
    }

    /// Samples that move limits on every tunable metric when enabled.
    static func activeTuning(_ baseline: SkeletonBaseline, deadZone: Double) -> PersonalTuning {
        var tuning = PersonalTuning()
        for metric in PersonalTuningEngine.tunableOrder {
            let limit = F.base(baseline, deadZone, metric)
            tuning.samples.append(F.sample(.isFine, metric, limit.upperBound, baseline: baseline))
        }
        return tuning
    }

    @Test(arguments: F.sliders)
    func untunedAnalyzersMatchBaseExactly(deadZone: Double) {
        for (name, baseline) in F.all {
            let plain = PostureAnalyzer(baseline: baseline, deadZone: deadZone)
            let expected = Self.run(plain)
            var disabled = Self.activeTuning(baseline, deadZone: deadZone)
            disabled.isEnabled = false
            let otherCalibration = Self.activeTuning(F.baseline(slouchPitchChange: 0.3), deadZone: deadZone)
            var conflicted = PersonalTuning()
            conflicted.samples = [
                F.sample(.shouldWarn, .headHeight, 0.07, baseline: baseline),
                F.sample(.isFine, .headHeight, 0.08, baseline: baseline),
            ]
            for tuning: PersonalTuning? in [nil, PersonalTuning(), disabled, otherCalibration, conflicted] {
                var analyzer = plain
                analyzer.retune(deadZone: deadZone, tuning: tuning)
                #expect(analyzer.personalLimits == nil, "\(name) \(deadZone)")
                #expect(Self.run(analyzer) == expected, "\(name) \(deadZone)")
            }
        }
    }

    @Test(arguments: F.sliders)
    func limitsForAnotherToleranceAreIgnored(deadZone: Double) {
        for (name, baseline) in F.all {
            let plain = PostureAnalyzer(baseline: baseline, deadZone: deadZone)
            let other = deadZone == 0.40 ? 0.0 : 0.40
            let limits = PersonalTuningEngine.personalLimits(
                baseline: baseline, deadZone: other, tuning: Self.activeTuning(baseline, deadZone: other))
            #expect(limits != nil, "\(name)")
            var analyzer = plain
            analyzer.personalLimits = limits
            for metric in PoseMetric.allCases {
                #expect(analyzer.thresholds(for: metric) == plain.baseThresholds(for: metric))
            }
            #expect(Self.run(analyzer) == Self.run(plain), "\(name) \(deadZone)")
        }
    }

    @Test func tunedAnalyzerActuallyDiffers() {
        // Control: the identity checks above would catch a real change.
        let baseline = F.standard
        let plain = PostureAnalyzer(baseline: baseline, deadZone: 0.15)
        var tuned = plain
        tuned.retune(deadZone: 0.15, tuning: Self.activeTuning(baseline, deadZone: 0.15))
        #expect(tuned.personalLimits != nil)
        #expect(Self.run(tuned) != Self.run(plain))
    }

    @Test func noSamplesDeriveBase() {
        for (_, baseline) in F.all {
            for deadZone in F.sliders {
                let base = PersonalTuningEngine.baseLimits(baseline, deadZone: deadZone)
                let expected = base.mapValues { EffectiveLimit(base: $0) }
                for tuning: PersonalTuning? in [nil, PersonalTuning()] {
                    #expect(PersonalTuningEngine.derive(base: base, tuning: tuning, baseline: baseline) == expected)
                }
            }
        }
    }

    @Test func headPitchIsNeverOverridden() {
        // Even hand-made limits claiming headPitch is tuned leave looking-down detection alone.
        var analyzer = PostureAnalyzer(baseline: F.standard, deadZone: 0.08)
        let fake = EffectiveLimit(enter: 9, full: 10, isTuned: true, clamped: false, conflicted: false)
        analyzer.personalLimits = PersonalLimits(deadZone: 0.08, limits: [.headPitch: fake])
        #expect(analyzer.thresholds(for: .headPitch) == analyzer.baseThresholds(for: .headPitch))
        let tuning = PersonalTuning(samples: [F.sample(.isFine, .headPitch, 0.6, baseline: F.standard)])
        let derived = PersonalTuningEngine.derive(
            base: PersonalTuningEngine.baseLimits(F.standard, deadZone: 0.08), tuning: tuning, baseline: F.standard)
        #expect(derived[.headPitch]?.isTuned == false)
    }

    @Test func detectorAnalyzerCarriesTheCalibrationsTuning() {
        var calibration = CameraCalibrationData(
            goodPostureY: 0.6, badPostureY: 0.5, neutralY: 0.55, postureRange: 0.1, cameraID: "cam",
            skeleton: F.standard)
        #expect(CameraPostureDetector.makeAnalyzer(for: calibration, deadZone: 0.15)?.personalLimits == nil)
        calibration.tuning = Self.activeTuning(F.standard, deadZone: 0.15)
        let analyzer = CameraPostureDetector.makeAnalyzer(for: calibration, deadZone: 0.15)
        #expect(analyzer?.personalLimits?.deadZone == 0.15)
        #expect(analyzer?.thresholds(for: .headHeight) != analyzer?.baseThresholds(for: .headHeight))
    }
}
