import Foundation

/// Counts chin tucks from eye span over shoulder width (`PoseMetrics.headForward`).
/// Pulling the chin straight back moves the head away from the camera, so the
/// eyes look slightly closer together relative to the shoulders.
struct ChinTuckCounter {
    /// How far below the relaxed value counts as tucked (4%, about 2-3 cm of retraction).
    var tuckDepth = 0.04
    /// Per-frame smoothing weight; Vision's eye positions jitter by a pixel or two.
    var smoothing = 0.4

    private(set) var count = 0
    private(set) var isTucked = false
    private var relaxed: Double?
    private var smoothed: Double?

    /// Feeds one frame's value; returns true when it completes a rep.
    mutating func ingest(_ headForward: Double?) -> Bool {
        guard let value = headForward else { return false }
        let current = smoothed.map { $0 + (value - $0) * smoothing } ?? value
        smoothed = current
        guard let reference = relaxed else {
            relaxed = current
            return false
        }

        if !isTucked {
            if current < reference * (1 - tuckDepth) {
                isTucked = true
            } else if current > reference {
                // Settle the reference on the relaxed head, drifting up only.
                relaxed = current
            }
            return false
        }

        // Released once back within half the depth: one rep.
        guard current > reference * (1 - tuckDepth / 2) else { return false }
        isTucked = false
        count += 1
        relaxed = current
        return true
    }

    mutating func reset() {
        count = 0
        isTucked = false
        relaxed = nil
        smoothed = nil
    }
}
