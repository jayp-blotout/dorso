import Foundation

/// What the Live view can show right now: the feed, or which empty state.
enum LiveViewAvailability: Equatable {
    enum Pause: Equatable {
        /// Nobody at the desk: the camera comes back with keyboard input.
        case away
        /// A user-requested timed pause, which can be resumed.
        case timed
        case other
    }

    enum CameraPermission: Equatable {
        case granted
        case notDetermined
        case denied
    }

    /// Tracking with AirPods; the Live view needs the camera.
    case airPods
    case permissionDenied
    case noCamera
    case disabled
    /// No camera calibration yet.
    case notCalibrated
    case calibrating
    case paused(Pause)
    /// Monitoring, but no frame has arrived yet.
    case startingCamera
    /// The feed is up. Without a skeleton there is no outline, no limits and no fine-tune.
    case live(hasSkeleton: Bool)

    var isLive: Bool {
        if case .live = self { return true }
        return false
    }

    static func resolve(
        state: TrackingFeature.State,
        permission: CameraPermission,
        hasCamera: Bool,
        hasFrames: Bool
    ) -> LiveViewAvailability {
        if state.activeSource == .airpods { return .airPods }
        if permission == .denied { return .permissionDenied }
        if !hasCamera { return .noCamera }
        switch state.effectiveAppState {
        case .disabled:
            return .disabled
        case .calibrating:
            return .calibrating
        case .paused(.noProfile):
            return .notCalibrated
        case .paused(.away):
            return .paused(.away)
        case .paused(.timed):
            return .paused(.timed)
        case .paused:
            return .paused(.other)
        case .monitoring:
            guard hasFrames else { return .startingCamera }
            return .live(hasSkeleton: state.cameraCalibration?.skeleton != nil)
        }
    }
}

/// The one status pill over the feed.
enum LiveStatus: Equatable {
    case noPerson
    case good
    /// The detector sees drift, but it hasn't become a warning yet.
    case drifting
    /// The store is warning; the issue says what about.
    case bad(PostureIssue?)

    static func resolve(state: TrackingFeature.State, frame: LiveFrame?) -> LiveStatus {
        guard let frame, frame.pose.isPersonVisible else { return .noPerson }
        if state.monitoringState.isCurrentlySlouching { return .bad(state.monitoringState.currentIssue) }
        if let reading = frame.reading, reading.isBadPosture || reading.severity > 0 { return .drifting }
        return .good
    }
}
