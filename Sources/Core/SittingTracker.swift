import Foundation

/// Tracks how long someone has actually been sitting at the desk, for the
/// stand-up reminder. Time only counts while they are present; a long enough
/// break (away from the camera, or the screen locked) counts as standing up.
struct SittingTracker: Equatable {
    var reminderInterval: TimeInterval
    /// If the reminder is ignored, remind again after this long.
    var snoozeInterval: TimeInterval = 10 * 60
    /// A break at least this long resets the sitting time.
    var breakLength: TimeInterval = 2 * 60

    private(set) var sittingSince: TimeInterval?
    private(set) var awaySince: TimeInterval?
    private(set) var nextReminder: TimeInterval?

    init(reminderInterval: TimeInterval) {
        self.reminderInterval = reminderInterval
    }

    /// At the desk and being tracked.
    mutating func present(at time: TimeInterval) {
        if let away = awaySince, time - away >= breakLength {
            sittingSince = nil
        }
        awaySince = nil
        if sittingSince == nil {
            sittingSince = time
            nextReminder = time + reminderInterval
        }
    }

    /// Seen leaving the desk (away pause, screen locked).
    mutating func away(at time: TimeInterval) {
        awaySince = awaySince ?? time
    }

    func isDue(at time: TimeInterval) -> Bool {
        guard sittingSince != nil, awaySince == nil, let next = nextReminder else { return false }
        return time >= next
    }

    /// Whole minutes sat so far.
    func minutesSitting(at time: TimeInterval) -> Int {
        guard let since = sittingSince else { return 0 }
        return Int((time - since) / 60)
    }

    mutating func reminderShown(at time: TimeInterval) {
        nextReminder = time + snoozeInterval
    }

    /// A new interval applies from now, without restarting the sitting time.
    mutating func setReminderInterval(_ interval: TimeInterval, at time: TimeInterval) {
        reminderInterval = interval
        if let since = sittingSince {
            nextReminder = max(since + interval, time)
        }
    }

    mutating func reset() {
        sittingSince = nil
        awaySince = nil
        nextReminder = nil
    }
}
