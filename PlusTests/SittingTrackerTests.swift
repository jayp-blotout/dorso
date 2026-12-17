import Testing

@testable import DorsoCore

@Suite("SittingTracker")
struct SittingTrackerTests {
    private let minute: Double = 60

    @Test func dueAfterTheIntervalOfPresence() {
        var tracker = SittingTracker(reminderInterval: 45 * minute)
        tracker.present(at: 0)
        #expect(tracker.isDue(at: 44 * minute) == false)
        #expect(tracker.isDue(at: 45 * minute))
        #expect(tracker.minutesSitting(at: 45 * minute) == 45)
    }

    @Test func aShortBreakDoesNotReset() {
        var tracker = SittingTracker(reminderInterval: 45 * minute)
        tracker.present(at: 0)
        tracker.away(at: 30 * minute)
        tracker.present(at: 31 * minute)  // a minute: grabbed a drink
        #expect(tracker.isDue(at: 45 * minute))
    }

    @Test func aRealBreakResets() {
        var tracker = SittingTracker(reminderInterval: 45 * minute)
        tracker.present(at: 0)
        tracker.away(at: 30 * minute)
        tracker.present(at: 35 * minute)  // five minutes away: stood up
        #expect(tracker.isDue(at: 45 * minute) == false)
        #expect(tracker.isDue(at: 80 * minute))
    }

    @Test func neverDueWhileAway() {
        var tracker = SittingTracker(reminderInterval: 45 * minute)
        tracker.present(at: 0)
        tracker.away(at: 44 * minute)
        #expect(tracker.isDue(at: 60 * minute) == false)
    }

    @Test func ignoredReminderSnoozes() {
        var tracker = SittingTracker(reminderInterval: 45 * minute)
        tracker.present(at: 0)
        tracker.reminderShown(at: 45 * minute)
        #expect(tracker.isDue(at: 50 * minute) == false)
        #expect(tracker.isDue(at: 55 * minute))
    }

    @Test func changingTheIntervalKeepsSittingTime() {
        var tracker = SittingTracker(reminderInterval: 60 * minute)
        tracker.present(at: 0)
        tracker.setReminderInterval(30 * minute, at: 40 * minute)
        #expect(tracker.isDue(at: 40 * minute))  // already sat 40 > 30
        #expect(tracker.minutesSitting(at: 40 * minute) == 40)
    }

    @Test func notDueBeforeEverSitting() {
        let tracker = SittingTracker(reminderInterval: 45 * minute)
        #expect(tracker.isDue(at: 1000 * minute) == false)
    }
}
