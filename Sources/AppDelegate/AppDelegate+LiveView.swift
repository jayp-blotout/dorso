import AppKit

/// The Live view window, when open. Builder L may change the fields freely.
struct LiveViewHostState {
    var controller: NSWindowController?
}

extension AppDelegate {
    /// STUB (Builder L): create or re-show the single Live view window.
    func showLiveView() {}

    func setLiveViewWarningSuppression(_ suppress: Bool) {
        applyTrackingAction(.setLiveViewWarningSuppression(suppress))
    }
}
