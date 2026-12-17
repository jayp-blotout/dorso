import Testing

@testable import DorsoCore

@Suite("ChinTuckCounter")
struct ChinTuckCounterTests {
    /// `frames` of `value` at 10 fps.
    private func hold(_ value: Double, frames: Int = 10, in counter: inout ChinTuckCounter) -> Int {
        var reps = 0
        for _ in 0..<frames where counter.ingest(value) { reps += 1 }
        return reps
    }

    @Test func countsATuckAndRelease() {
        var counter = ChinTuckCounter()
        _ = hold(0.25, in: &counter)
        #expect(hold(0.235, in: &counter) == 0)  // 6% back: tucked
        #expect(counter.isTucked)
        #expect(hold(0.25, in: &counter) == 1)  // back to relaxed
        #expect(counter.count == 1)
    }

    @Test func countsFiveInARow() {
        var counter = ChinTuckCounter()
        _ = hold(0.25, in: &counter)
        for _ in 0..<5 {
            _ = hold(0.235, in: &counter)
            _ = hold(0.25, in: &counter)
        }
        #expect(counter.count == 5)
    }

    @Test func jitterIsNotARep() {
        var counter = ChinTuckCounter()
        _ = hold(0.25, in: &counter)
        for i in 0..<60 { _ = counter.ingest(i.isMultiple(of: 2) ? 0.247 : 0.253) }  // ±1.2%
        #expect(counter.count == 0)
    }

    @Test func aHalfTuckIsNotARep() {
        var counter = ChinTuckCounter()
        _ = hold(0.25, in: &counter)
        _ = hold(0.245, in: &counter)  // 2%
        _ = hold(0.25, in: &counter)
        #expect(counter.count == 0)
    }

    @Test func missingFramesAreIgnored() {
        var counter = ChinTuckCounter()
        _ = hold(0.25, in: &counter)
        #expect(counter.ingest(nil) == false)
        _ = hold(0.235, in: &counter)
        #expect(hold(0.25, in: &counter) == 1)
    }
}
