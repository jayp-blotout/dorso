import Testing

@testable import DorsoCore

@Suite("SpringRamp")
struct SpringRampTests {
    private func run(_ ramp: inout SpringRamp, seconds: Double, fps: Double = 60) {
        for _ in 0..<Int(seconds * fps) { ramp.advance(by: 1 / fps) }
    }

    @Test func startsSettledAtZero() {
        let ramp = SpringRamp(riseTime: 1, fallTime: 0.5)
        #expect(ramp.value == 0)
        #expect(ramp.isSettled)
    }

    @Test func reachesTargetWithinRiseTimeAndSnaps() {
        var ramp = SpringRamp(riseTime: 1, fallTime: 0.5)
        ramp.target = 1
        run(&ramp, seconds: 1.0)
        #expect(ramp.value > 0.975)  // the 2% point, allowing for integration error
        run(&ramp, seconds: 0.6)
        #expect(ramp.value == 1)
        #expect(ramp.isSettled)
    }

    @Test func startsGently() {
        // Zero initial velocity: after 5% of the rise time it has barely moved,
        // unlike a linear or exponential ramp that jumps at once.
        var ramp = SpringRamp(riseTime: 1, fallTime: 0.5)
        ramp.target = 1
        run(&ramp, seconds: 0.05)
        #expect(ramp.value < 0.05)
    }

    @Test func neverOvershootsOrLeavesRange() {
        var ramp = SpringRamp(riseTime: 0.3, fallTime: 0.1)
        ramp.target = 0.6
        var previous = ramp.value
        for _ in 0..<240 {
            ramp.advance(by: 1 / 60)
            #expect(ramp.value <= 0.6 + SpringRamp.tolerance)
            #expect(ramp.value >= previous - 1e-9)  // monotonic while rising
            previous = ramp.value
        }
    }

    @Test func fallsFasterThanItRises() {
        var rising = SpringRamp(riseTime: 1.6, fallTime: 0.45)
        rising.target = 1
        run(&rising, seconds: 0.45)

        var falling = SpringRamp(riseTime: 1.6, fallTime: 0.45)
        falling.reset(to: 1)
        falling.target = 0
        run(&falling, seconds: 0.45)

        #expect(falling.value < 0.03)
        #expect(rising.value < 0.9)
    }

    @Test func isFrameRateIndependent() {
        var at60 = SpringRamp(riseTime: 1, fallTime: 0.5)
        var at120 = SpringRamp(riseTime: 1, fallTime: 0.5)
        at60.target = 1
        at120.target = 1
        run(&at60, seconds: 0.5, fps: 60)
        run(&at120, seconds: 0.5, fps: 120)
        #expect(abs(at60.value - at120.value) < 0.01)
    }

    @Test func stallDoesNotFlingTheValue() {
        var ramp = SpringRamp(riseTime: 1, fallTime: 0.5)
        ramp.target = 1
        ramp.advance(by: 10)  // e.g. the Mac woke from sleep
        #expect(ramp.value <= 1)
        #expect(ramp.value < 0.9)  // only maxStep (0.25 s) of motion was simulated
    }

    @Test func retargetingMidFlightBendsInsteadOfJumping() {
        var ramp = SpringRamp(riseTime: 1, fallTime: 1)
        ramp.target = 1
        run(&ramp, seconds: 0.3)
        let before = ramp.value
        ramp.target = 0.2
        ramp.advance(by: 1 / 60)
        #expect(abs(ramp.value - before) < 0.05)
    }

    @Test func targetIsClampedToUnitRange() {
        var ramp = SpringRamp(riseTime: 1, fallTime: 1)
        ramp.target = 3
        #expect(ramp.target == 1)
        ramp.target = -2
        #expect(ramp.target == 0)
    }
}
