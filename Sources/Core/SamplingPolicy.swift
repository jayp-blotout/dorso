import Foundation

/// How often the camera detector analyses a frame. Posture changes over
/// seconds, so steady good posture is sampled slowly and any drift toward a
/// limit switches straight back to full speed.
enum SamplingPolicy {
    /// Fastest sampling: calibrating, or confirming a slouch and its recovery.
    static let activeInterval: TimeInterval = 0.1
    /// Once posture has sat well inside its limits for `settleTime`.
    static let idleInterval: TimeInterval = 0.5
    static let settleTime: TimeInterval = 3
    /// Nobody in front of the camera.
    static let awayInterval: TimeInterval = 1
    /// On battery, every interval is this much longer.
    static let batteryFactor: Double = 2

    /// - Parameters:
    ///   - base: the detection mode's interval while posture is moving.
    ///   - needsFullSpeed: calibrating, or currently slouching.
    ///   - stableFor: how long posture has been well inside its limits, if it is.
    static func interval(
        base: TimeInterval,
        onBattery: Bool,
        isAway: Bool,
        needsFullSpeed: Bool,
        stableFor: TimeInterval?
    ) -> TimeInterval {
        let factor = onBattery ? batteryFactor : 1
        if isAway { return awayInterval * factor }
        if needsFullSpeed { return activeInterval * factor }
        if let stableFor, stableFor >= settleTime { return max(base, idleInterval * factor) }
        return max(base, activeInterval * factor)
    }

    /// Frames per second to ask the camera for, so it never captures frames that
    /// sampling would throw away.
    static func cameraFrameRate(onBattery: Bool) -> Double {
        1 / (activeInterval * (onBattery ? batteryFactor : 1))
    }

    /// Smooth video while the Live view shows the feed; Vision still samples at `interval`.
    static let previewFrameRate: Double = 30

    static func cameraFrameRate(onBattery: Bool, previewing: Bool) -> Double {
        previewing ? previewFrameRate : cameraFrameRate(onBattery: onBattery)
    }
}
