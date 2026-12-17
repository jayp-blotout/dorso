import CoreGraphics
import Foundation

/// Turns the frames captured at one calibration point into a single sample.
enum CalibrationCapture {
    /// Frames collected per point (~1 s on camera); their median becomes the sample.
    static let framesPerPoint = 8

    /// The median of each value, so a blink or twitch in one frame can't skew the point.
    static func combine(_ frames: [CalibrationSample], phase: CalibrationPhase) -> CalibrationSample? {
        let cameraFrames = frames.compactMap { frame -> CameraCalibrationSample? in
            if case .camera(let sample) = frame { return sample }
            return nil
        }
        if !cameraFrames.isEmpty {
            let metrics = cameraFrames.compactMap(\.metrics)
            return .camera(
                CameraCalibrationSample(
                    noseY: CGFloat(median(cameraFrames.map { Double($0.noseY) }) ?? 0.5),
                    faceWidth: median(cameraFrames.compactMap { $0.faceWidth.map(Double.init) }).map { CGFloat($0) },
                    metrics: metrics.isEmpty ? nil : PoseMetrics.median(of: metrics),
                    phase: phase
                ))
        }

        let motionFrames = frames.compactMap { frame -> AirPodsCalibrationSample? in
            if case .airPods(let sample) = frame { return sample }
            return nil
        }
        guard let pitch = median(motionFrames.map(\.pitch)),
            let roll = median(motionFrames.map(\.roll)),
            let yaw = median(motionFrames.map(\.yaw))
        else { return nil }
        return .airPods(AirPodsCalibrationSample(pitch: pitch, roll: roll, yaw: yaw))
    }

    /// Whether a deliberate slouch moved the body more than sensor noise.
    /// True when it can't be judged (shoulders unseen), so calibration isn't blocked.
    static func isDistinctSlouch(_ slouch: CalibrationSample, from tall: CalibrationSample?) -> Bool {
        guard case .camera(let slouchSample) = slouch, case .camera(let tallSample)? = tall,
            let slouchMetrics = slouchSample.metrics, let tallMetrics = tallSample.metrics,
            slouchMetrics.headHeight != nil, tallMetrics.headHeight != nil
        else { return true }
        return [PoseMetric.headHeight, .headForward, .shoulderTilt].contains { metric in
            guard let a = slouchMetrics.value(metric), let b = tallMetrics.value(metric) else { return false }
            return abs(a - b) > metric.noiseFloor * 2
        }
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}
