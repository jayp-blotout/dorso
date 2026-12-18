import Foundation

/// One analyzed camera frame for the Live view. Never enters the store.
struct LiveFrame: Equatable {
    let pose: PoseFrame
    /// Nil when nobody is in view.
    let metrics: PoseMetrics?
    /// What the detector reported this frame; nil when not monitoring or no face.
    let reading: PostureReading?
    /// Capture-queue uptime, for throttling and the ~1 s capture.
    let time: TimeInterval
}

/// Rows in the Live view's metrics list. headRoll is display-only.
enum LiveMetric: String, CaseIterable, Identifiable {
    case headHeight, headForward, shoulderTilt, headPitch, headRoll

    var id: String { rawValue }

    /// The limited metric behind this row; nil for headRoll (value only, no limit or tick).
    var poseMetric: PoseMetric? {
        switch self {
        case .headHeight: return .headHeight
        case .headForward: return .headForward
        case .shoulderTilt: return .shoulderTilt
        case .headPitch: return .headPitch
        case .headRoll: return nil
        }
    }

    var isTunable: Bool { poseMetric.map { PersonalTuningEngine.tunable.contains($0) } ?? false }

    func value(in metrics: PoseMetrics) -> Double? {
        poseMetric.map { metrics.value($0) } ?? metrics.headRoll
    }
}
