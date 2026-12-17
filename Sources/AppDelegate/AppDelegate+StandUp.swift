import AppKit

/// Everything the stand-up reminder keeps between events.
struct StandUpReminderState {
    var isEnabled = true
    var minutes = 45
    var tracker = SittingTracker(reminderInterval: 45 * 60)
    var timer: Timer?
}

extension AppDelegate {
    // MARK: - Stand-Up Reminder

    /// Reminds to stand up after this long actually sitting at the desk.
    var standUpReminderEnabled: Bool {
        get { standUp.isEnabled }
        set {
            standUp.isEnabled = newValue
            syncStandUpReminder(to: trackingStore.withState { $0.effectiveAppState })
        }
    }

    var standUpReminderMinutes: Int {
        get { standUp.minutes }
        set {
            standUp.minutes = newValue
            standUp.tracker.setReminderInterval(TimeInterval(newValue * 60), at: ProcessInfo.processInfo.systemUptime)
            syncStandUpReminder(to: trackingStore.withState { $0.effectiveAppState })
        }
    }

    /// Sitting time counts only while monitoring; seen leaving (away, locked)
    /// starts a break. Other pauses keep the time but never remind.
    func syncStandUpReminder(to state: AppState) {
        standUp.timer?.invalidate()
        standUp.timer = nil
        guard standUpReminderEnabled else {
            standUp.tracker.reset()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        switch state {
        case .monitoring:
            standUp.tracker.present(at: now)
            scheduleStandUpTimer(now: now)
        case .paused(.away), .paused(.screenLocked):
            standUp.tracker.away(at: now)
        default:
            break
        }
    }

    /// One timer, armed for the next reminder; nothing runs in between.
    private func scheduleStandUpTimer(now: TimeInterval) {
        guard let next = standUp.tracker.nextReminder else { return }
        let timer = Timer(timeInterval: max(1, next - now), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.standUpReminderDue() }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        standUp.timer = timer
    }

    func standUpReminderDue() {
        standUp.timer = nil
        let now = ProcessInfo.processInfo.systemUptime
        let isMonitoring = trackingStore.withState { $0.effectiveAppState } == .monitoring
        guard standUpReminderEnabled, isMonitoring, standUp.tracker.isDue(at: now) else { return }

        // Never interrupt a posture warning or the away note; try again after the snooze.
        let current = coachingHUD.message
        if !windows.isEmpty, current == nil || current?.autoHideDelay != nil {
            if !coachingHUD.hasWindow {
                withAccessoryActivationPolicy { coachingHUD.prepareWindow() }
            }
            coachingHUD.show(.standUp(minutes: standUp.tracker.minutesSitting(at: now)))
        }
        standUp.tracker.reminderShown(at: now)
        scheduleStandUpTimer(now: now)
    }
}
