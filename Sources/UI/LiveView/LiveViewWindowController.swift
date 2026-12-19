import AppKit
import SwiftUI

/// The single Live view window. Closing it releases the camera hooks, full
/// speed, the preview and the warning pause (see `LiveViewModel.stop`).
@MainActor
final class LiveViewWindowController: NSWindowController, NSWindowDelegate {
    let model: LiveViewModel
    var onClose: (() -> Void)?

    init(model: LiveViewModel) {
        self.model = model
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1040, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = L("live.title")
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 800, height: 520)
        window.contentViewController = NSHostingController(rootView: LiveView(model: model))
        window.setContentSize(NSSize(width: 1040, height: 640))
        super.init(window: window)
        window.delegate = self
        if !window.setFrameUsingName("LiveViewWindow") || !window.isFullyOnScreen {
            window.centerOnActiveScreen()
        }
        window.setFrameAutosaveName("LiveViewWindow")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func windowDidMiniaturize(_ notification: Notification) {
        model.suspend()
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        model.resume()
    }

    func windowWillClose(_ notification: Notification) {
        model.stop()
        // Tears down the preview view, which detaches its layer from the session.
        window?.contentViewController = nil
        onClose?()
    }
}
