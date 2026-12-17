import AppKit
import CoreGraphics

extension AppDelegate {
    // MARK: - Overlay Windows

    func setupOverlayWindows() {
        for screen in NSScreen.screens {
            let frame = screen.overlayFrame(fullScreen: useFullScreenOverlay)
            let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.level = .aboveFullscreen
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.ignoresMouseEvents = true
            window.hasShadow = false

            let blurView = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
            blurView.blendingMode = .behindWindow
            blurView.material = .fullScreenUI
            blurView.state = .active
            blurView.alphaValue = 0

            window.contentView = blurView
            window.orderFrontRegardless()
            windows.append(window)
            blurViews.append(blurView)
        }
    }

    /// Pushes the settings that warning overlay windows are built from into the
    /// manager. Every path that sets up or rebuilds the manager's windows must
    /// call this first so the manager never renders from stale settings.
    func syncWarningOverlaySettings() {
        warningOverlayManager.mode = activeWarningMode
        warningOverlayManager.warningColor = activeWarningColor
        warningOverlayManager.useFullScreenOverlay = useFullScreenOverlay
    }

    func rebuildOverlayWindows() {
        for window in windows {
            window.orderOut(nil)
        }
        windows.removeAll()
        blurViews.removeAll()
        // New blur views start at alpha 0 and fresh window numbers carry no CGS
        // blur; restart the ramp from 0 so the next frame animates them back up.
        blurRamp.reset(to: 0)
        appliedBlurRadius = -1
        withAccessoryActivationPolicy {
            setupOverlayWindows()

            if activeWarningMode.usesWarningOverlay {
                syncWarningOverlaySettings()
                warningOverlayManager.rebuildOverlayWindows()
            }
        }
        updateBlur()
    }

    func clearBlur() {
        blurRamp.reset(to: 0)
        appliedBlurRadius = -1
        applyBlur()
        stopOverlayAnimationIfSettled()
    }

    func switchWarningMode() {
        clearBlur()

        syncWarningOverlaySettings()

        warningOverlayManager.reset(to: 0)

        for window in warningOverlayManager.windows {
            window.orderOut(nil)
        }
        warningOverlayManager.windows.removeAll()
        warningOverlayManager.overlayViews.removeAll()

        if activeWarningMode.usesWarningOverlay {
            withAccessoryActivationPolicy {
                warningOverlayManager.setupOverlayWindows()
            }
        }
    }

    func updateWarningColor(_ color: NSColor) {
        warningOverlayManager.updateColor(color)
    }

    /// Points the blur and warning overlay at the current posture state and
    /// starts the animation if either has somewhere to go. Cheap when nothing
    /// changed, so every store transition calls it.
    func updateBlur() {
        // Only an active session warns; a paused or disabled app shows nothing.
        let isActive = trackingStore.withState { $0.effectiveAppState.isActive }
        let privacyBlur: Double = isActive && isCurrentlyAway ? 1 : 0
        let postureIntensity = isActive ? Double(postureWarningIntensity) : 0

        switch activeWarningMode {
        case .blur:
            blurRamp.target = max(privacyBlur, postureIntensity)
            warningOverlayManager.targetIntensity = 0
        case .none:
            blurRamp.target = privacyBlur
            warningOverlayManager.targetIntensity = 0
        case .glow, .border, .solid:
            blurRamp.target = privacyBlur
            warningOverlayManager.targetIntensity = CGFloat(postureIntensity)
        }

        startOverlayAnimationIfNeeded()
    }

    private func startOverlayAnimationIfNeeded() {
        guard overlayAnimationTimer == nil else { return }
        guard !blurRamp.isSettled || !warningOverlayManager.isSettled else { return }

        lastOverlayFrameTime = nil
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.stepOverlayAnimation() }
        }
        timer.tolerance = 1.0 / 240.0
        // .common keeps it animating while a menu is open or a window resizes.
        RunLoop.main.add(timer, forMode: .common)
        overlayAnimationTimer = timer
    }

    private func stepOverlayAnimation() {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = lastOverlayFrameTime.map { now - $0 } ?? (1.0 / 60.0)
        lastOverlayFrameTime = now

        blurRamp.advance(by: elapsed)
        warningOverlayManager.advance(by: elapsed)
        applyBlur()
        stopOverlayAnimationIfSettled()
    }

    private func stopOverlayAnimationIfSettled() {
        guard blurRamp.isSettled, warningOverlayManager.isSettled else { return }
        overlayAnimationTimer?.invalidate()
        overlayAnimationTimer = nil
        lastOverlayFrameTime = nil
    }

    /// Pushes the ramp's current value to every blur window.
    private func applyBlur() {
        let blur = blurRamp.value
        let radius = Int32((blur * 64).rounded())
        let visualEffectAlpha = CGFloat(min(1.0, sqrt(blur) * 1.2))

        #if APP_STORE
            for blurView in blurViews {
                blurView.alphaValue = visualEffectAlpha
            }
        #else
            if !useCompatibilityMode,
                let getConnectionID = cgsMainConnectionID,
                let setBlurRadius = cgsSetWindowBackgroundBlurRadius
            {
                // The window server only takes whole radii; skip frames that round the same.
                guard radius != appliedBlurRadius else { return }
                let cid = getConnectionID()
                for window in windows {
                    _ = setBlurRadius(cid, UInt32(window.windowNumber), radius)
                }
            } else {
                for blurView in blurViews {
                    blurView.alphaValue = visualEffectAlpha
                }
            }
        #endif
        appliedBlurRadius = radius
    }
}
