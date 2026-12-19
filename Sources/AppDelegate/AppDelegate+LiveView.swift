import AppKit

/// The Live view window, when open.
struct LiveViewHostState {
    var controller: LiveViewWindowController?
}

extension AppDelegate {
    /// Creates or re-shows the single Live view window.
    func showLiveView() {
        if let controller = liveView.controller {
            controller.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let model = LiveViewModel(appDelegate: self)
        let controller = LiveViewWindowController(model: model)
        controller.onClose = { [weak self, weak controller] in
            MainActor.assumeIsolated { self?.liveViewClosed(controller?.window) }
        }
        liveView.controller = controller
        model.start()
        controller.showWindow(nil)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func liveViewClosed(_ window: NSWindow?) {
        liveView.controller = nil
        restoreAccessoryActivationPolicyIfNeeded(excluding: window)
    }

    func setLiveViewWarningSuppression(_ suppress: Bool) {
        applyTrackingAction(.setLiveViewWarningSuppression(suppress))
    }
}
