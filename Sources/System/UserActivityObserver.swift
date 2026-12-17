import CoreGraphics
import Foundation

/// Notices the keyboard or trackpad being used, with no permission needed:
/// it reads the system's input idle time, twice a second, and only while
/// watching (during the away pause, when the camera is off).
final class UserActivityObserver {
    var onActivity: (() -> Void)?
    /// Seconds since the last keyboard, mouse or trackpad input; replaceable for tests.
    var secondsSinceLastInput: () -> TimeInterval = UserActivityObserver.systemSecondsSinceLastInput
    /// Monotonic clock; replaceable for tests.
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    private var timer: Timer?
    private var watchStart: TimeInterval = 0

    var isWatching: Bool { timer != nil }

    func startWatching() {
        guard timer == nil else { return }
        watchStart = now()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.check()
        }
        timer.tolerance = 0.25
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stopWatching() {
        timer?.invalidate()
        timer = nil
    }

    func check() {
        guard isWatching else { return }
        let watchedFor = now() - watchStart
        guard Self.hasInteracted(secondsSinceLastInput: secondsSinceLastInput(), watchingFor: watchedFor) else {
            return
        }
        stopWatching()
        onActivity?()
    }

    /// Input newer than the start of watching means someone is back.
    static func hasInteracted(secondsSinceLastInput: TimeInterval, watchingFor: TimeInterval) -> Bool {
        secondsSinceLastInput < watchingFor
    }

    static func systemSecondsSinceLastInput() -> TimeInterval {
        guard let anyInput = CGEventType(rawValue: UInt32.max) else { return .infinity }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    deinit {
        stopWatching()
    }
}
