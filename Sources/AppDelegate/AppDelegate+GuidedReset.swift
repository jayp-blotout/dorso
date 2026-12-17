import AppKit

/// The guided reset window and when to suggest it.
struct GuidedResetState {
    var controller: GuidedResetController?
    /// When recent slouch warnings started.
    var recentSlouches: [TimeInterval] = []
    var lastSuggested: TimeInterval?
    /// Shown in place of the next "that's it", so it never covers a warning.
    var pendingSuggestion = false
}

extension AppDelegate {
    // MARK: - Guided Reset

    /// This many warnings within `suggestionWindow` suggests a reset...
    static let slouchesBeforeSuggestion = 4
    static let suggestionWindow: TimeInterval = 20 * 60
    /// ...at most this often.
    static let suggestionCooldown: TimeInterval = 60 * 60

    func startGuidedReset() {
        if let controller = guidedReset.controller {
            controller.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let controller = GuidedResetController()
        controller.appDelegate = self
        controller.onFinish = { [weak self] in
            MainActor.assumeIsolated { self?.guidedResetFinished() }
        }
        guidedReset.controller = controller
        coachingHUD.hide()
        updateBlur()

        let isCameraWatching = activeTrackingSource == .camera && cameraDetector.isActive
        if isCameraWatching { cameraDetector.setFullSpeed(true) }
        controller.start(detector: isCameraWatching ? cameraDetector : nil)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func guidedResetFinished() {
        guidedReset.controller = nil
        cameraDetector.setFullSpeed(false)
        guidedReset.recentSlouches.removeAll()
        updateBlur()
    }

    /// Repeated warnings suggest the reset, gently and not too often.
    func noteSlouchForResetSuggestion() {
        let now = ProcessInfo.processInfo.systemUptime
        guidedReset.recentSlouches.append(now)
        guidedReset.recentSlouches.removeAll { now - $0 > Self.suggestionWindow }
        guard guidedReset.recentSlouches.count >= Self.slouchesBeforeSuggestion, guidedReset.controller == nil,
            guidedReset.lastSuggested.map({ now - $0 >= Self.suggestionCooldown }) ?? true
        else { return }
        guidedReset.lastSuggested = now
        guidedReset.recentSlouches.removeAll()
        guidedReset.pendingSuggestion = true
    }
}
