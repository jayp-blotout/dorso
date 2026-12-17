import Foundation

/// Eases a 0...1 value toward a target with a critically damped spring.
///
/// Advance it by real elapsed time, so it moves the same on a 60 Hz or 120 Hz
/// display and survives a stalled frame. It starts and stops with zero velocity
/// and never overshoots, so retargeting mid-flight (severity changes every
/// reading) bends the motion instead of jumping.
struct SpringRamp: Equatable {
    /// Seconds to get within 2% of a higher / lower target.
    var riseTime: TimeInterval
    var fallTime: TimeInterval

    private(set) var value: Double = 0
    private(set) var velocity: Double = 0
    var target: Double = 0 {
        didSet { target = Self.clamp(target) }
    }

    /// Within this of the target and slower than `velocityTolerance` per second,
    /// the ramp is settled and snaps onto the target. Both sit below what can be
    /// seen (0.002 is an eighth of one blur-radius step), so the animation timer
    /// stops as soon as the motion is invisible rather than ~40% later.
    static let tolerance = 0.002
    static let velocityTolerance = 0.01
    /// Longest step simulated per call: a long stall must not fling the value.
    static let maxStep: TimeInterval = 0.25

    init(riseTime: TimeInterval, fallTime: TimeInterval) {
        self.riseTime = riseTime
        self.fallTime = fallTime
    }

    var isSettled: Bool {
        abs(value - target) < Self.tolerance && abs(velocity) < Self.velocityTolerance
    }

    /// Moves the value toward the target by `elapsed` seconds of spring motion.
    mutating func advance(by elapsed: TimeInterval) {
        var remaining = min(max(elapsed, 0), Self.maxStep)
        while remaining > 0, !isSettled {
            // Small fixed substeps keep the integration exact enough to never overshoot.
            let step = min(remaining, 1.0 / 240.0)
            remaining -= step
            let settleTime = target >= value ? riseTime : fallTime
            // (1 + ωt)e^(-ωt) = 0.02 at ωt ≈ 5.83: within 2% after `settleTime`.
            let omega = 5.83 / max(settleTime, 0.001)
            let acceleration = omega * omega * (target - value) - 2 * omega * velocity
            velocity += acceleration * step
            value = Self.clamp(value + velocity * step)
        }
        if isSettled { snapToTarget() }
    }

    /// Jumps straight to `value`, e.g. when the windows showing it were rebuilt.
    mutating func reset(to newValue: Double) {
        value = Self.clamp(newValue)
        target = value
        velocity = 0
    }

    private mutating func snapToTarget() {
        value = target
        velocity = 0
    }

    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
}
