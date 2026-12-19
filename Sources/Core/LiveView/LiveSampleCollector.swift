import Foundation

/// Collects about a second of live frames for one Fine-tune press, paced by the
/// frames' own capture times (never a timer), and reduces them to a median.
struct LiveSampleCollector: Equatable {
    enum Step: Equatable {
        /// Still collecting; progress 0...1.
        case collecting(progress: Double)
        /// Done: the per-metric median of the collected frames.
        case finished(PoseMetrics)
        /// Nobody in view mid-capture; start over.
        case lostPerson
    }

    static let duration: TimeInterval = 1
    /// At 10 Hz a second is ~10 frames; fewer means the camera stalled.
    static let minimumFrames = 5

    let kind: TuningKind
    private(set) var samples: [PoseMetrics] = []
    private(set) var startTime: TimeInterval?

    init(kind: TuningKind) {
        self.kind = kind
    }

    var progress: Double {
        guard let startTime, let last = lastTime else { return 0 }
        return min(1, (last - startTime) / Self.duration)
    }

    private var lastTime: TimeInterval?

    mutating func ingest(_ frame: LiveFrame) -> Step {
        guard let metrics = frame.metrics, metrics.noseY != nil else {
            samples.removeAll()
            startTime = nil
            lastTime = nil
            return .lostPerson
        }
        let start = startTime ?? frame.time
        startTime = start
        lastTime = frame.time
        samples.append(metrics)
        if frame.time - start >= Self.duration, samples.count >= Self.minimumFrames {
            return .finished(PoseMetrics.median(of: samples))
        }
        return .collecting(progress: progress)
    }
}
