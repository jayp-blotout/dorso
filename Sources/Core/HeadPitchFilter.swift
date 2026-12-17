import Foundation

/// Turns raw AirPods head-pitch samples (~25 Hz) into steady readings.
///
/// Smooths sensor jitter and reports at most every `reportInterval`, so the
/// tracking store sees ~10 readings a second instead of every sample.
struct HeadPitchFilter {
    /// Time constant of the exponential smoothing.
    var smoothingTime: TimeInterval = 0.25
    /// Minimum spacing between reports.
    var reportInterval: TimeInterval = 0.1

    private(set) var smoothedPitch: Double?
    private var lastSampleTime: TimeInterval?
    private var lastReportTime: TimeInterval?

    /// Feeds one sample (radians, seconds); returns the smoothed pitch when a report is due.
    mutating func ingest(pitch: Double, at time: TimeInterval) -> Double? {
        if let previous = smoothedPitch, let lastTime = lastSampleTime, time > lastTime {
            // Weight by real elapsed time so an irregular sample rate smooths the same.
            let weight = 1 - exp(-(time - lastTime) / max(smoothingTime, 0.001))
            smoothedPitch = previous + (pitch - previous) * weight
        } else if smoothedPitch == nil {
            smoothedPitch = pitch
        }
        lastSampleTime = time

        if let lastReport = lastReportTime, time - lastReport < reportInterval {
            return nil
        }
        lastReportTime = time
        return smoothedPitch
    }

    mutating func reset() {
        smoothedPitch = nil
        lastSampleTime = nil
        lastReportTime = nil
    }
}

/// Forward-lean posture from head pitch relative to the calibrated neutral.
enum HeadPitchPosture {
    /// Leaving the bad state needs the head 30% further back than entering it,
    /// so a head held near the limit doesn't flicker between good and bad.
    static let exitRatio = 0.7

    /// `pitchDelta` is current minus neutral (negative = leaning forward / looking down).
    /// Leaning back is never bad (stretching).
    static func evaluate(
        pitchDelta: Double,
        threshold: Double,
        maxExcessForFullSeverity: Double,
        wasBad: Bool
    ) -> (isBad: Bool, severity: Double) {
        let activeThreshold = wasBad ? threshold * exitRatio : threshold
        let isBad = pitchDelta < -activeThreshold
        guard isBad else { return (false, 0) }
        let excess = -pitchDelta - threshold
        // Held bad inside the hysteresis band still warns, or the blur would flicker.
        return (true, min(1, max(0.01, excess / max(maxExcessForFullSeverity, 0.001))))
    }
}
