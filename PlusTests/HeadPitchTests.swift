import Testing

@testable import DorsoCore

@Suite("HeadPitchFilter")
struct HeadPitchFilterTests {
    @Test func firstSampleReportsImmediately() {
        var filter = HeadPitchFilter()
        #expect(filter.ingest(pitch: 0.3, at: 10) == 0.3)
    }

    @Test func reportsAtMostEveryInterval() {
        var filter = HeadPitchFilter()
        var reports = 0
        // 25 Hz for 2 seconds
        for i in 0..<50 where filter.ingest(pitch: 0, at: Double(i) / 25) != nil {
            reports += 1
        }
        #expect(reports <= 21)  // ~10 a second, not 50
        #expect(reports >= 15)
    }

    @Test func smoothsASingleSpike() {
        var filter = HeadPitchFilter()
        _ = filter.ingest(pitch: 0, at: 0)
        _ = filter.ingest(pitch: 0, at: 0.04)
        _ = filter.ingest(pitch: 1, at: 0.08)  // one-sample jolt
        #expect((filter.smoothedPitch ?? 1) < 0.2)
    }

    @Test func followsASustainedChange() {
        var filter = HeadPitchFilter()
        _ = filter.ingest(pitch: 0, at: 0)
        for i in 1...50 { _ = filter.ingest(pitch: -0.5, at: Double(i) / 25) }
        #expect(abs((filter.smoothedPitch ?? 0) + 0.5) < 0.01)
    }

    @Test func resetForgetsHistory() {
        var filter = HeadPitchFilter()
        _ = filter.ingest(pitch: 1, at: 0)
        filter.reset()
        #expect(filter.smoothedPitch == nil)
        #expect(filter.ingest(pitch: -1, at: 0.01) == -1)
    }
}

@Suite("HeadPitchPosture")
struct HeadPitchPostureTests {
    private func evaluate(_ delta: Double, wasBad: Bool) -> (isBad: Bool, severity: Double) {
        HeadPitchPosture.evaluate(pitchDelta: delta, threshold: 0.2, maxExcessForFullSeverity: 0.3, wasBad: wasBad)
    }

    @Test func leaningBackIsNeverBad() {
        #expect(evaluate(0.8, wasBad: false).isBad == false)
        #expect(evaluate(0.8, wasBad: true).isBad == false)
    }

    @Test func entersBadPastThreshold() {
        #expect(evaluate(-0.19, wasBad: false).isBad == false)
        #expect(evaluate(-0.21, wasBad: false).isBad == true)
    }

    @Test func hysteresisHoldsBadUntilWellBackInside() {
        // Between 70% and 100% of the threshold: stays whatever it was.
        #expect(evaluate(-0.17, wasBad: true).isBad == true)
        #expect(evaluate(-0.17, wasBad: false).isBad == false)
        #expect(evaluate(-0.13, wasBad: true).isBad == false)
    }

    @Test func severityScalesPastThresholdAndCaps() {
        #expect(abs(evaluate(-0.2 - 0.15, wasBad: false).severity - 0.5) < 1e-9)
        #expect(evaluate(-2, wasBad: false).severity == 1)
        #expect(evaluate(-0.17, wasBad: true).severity > 0)  // held bad: still warns, no flicker
    }
}
