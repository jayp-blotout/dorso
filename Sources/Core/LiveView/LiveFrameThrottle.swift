import Foundation

/// Decides which live frames reach the window: the overlay redraws often,
/// the numbers change slowly enough to read ("calm jitter").
struct LiveFrameThrottle {
    struct Decision: Equatable {
        var overlay: Bool
        var numbers: Bool
    }

    var overlayInterval: TimeInterval = 1.0 / 15.0
    var numbersInterval: TimeInterval = 0.2

    private var lastOverlay: TimeInterval?
    private var lastNumbers: TimeInterval?

    init(overlayInterval: TimeInterval = 1.0 / 15.0, numbersInterval: TimeInterval = 0.2) {
        self.overlayInterval = overlayInterval
        self.numbersInterval = numbersInterval
    }

    /// `time` is the frame's capture time; a frame older than the last one shown restarts the clock.
    mutating func decide(at time: TimeInterval) -> Decision {
        let overlay = Self.isDue(time, last: lastOverlay, interval: overlayInterval)
        let numbers = Self.isDue(time, last: lastNumbers, interval: numbersInterval)
        if overlay { lastOverlay = time }
        if numbers { lastNumbers = time }
        return Decision(overlay: overlay, numbers: numbers)
    }

    mutating func reset() {
        lastOverlay = nil
        lastNumbers = nil
    }

    private static func isDue(_ time: TimeInterval, last: TimeInterval?, interval: TimeInterval) -> Bool {
        guard let last, time >= last else { return true }
        // Small tolerance so a 10 Hz stream isn't dropped to 5 Hz by timestamp jitter.
        return time - last >= interval * 0.9
    }
}
