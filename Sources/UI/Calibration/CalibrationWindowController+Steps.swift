import AppKit

// MARK: - Steps and Capture

extension CalibrationWindowController {
    /// Where to look: a ring on the screen, or nowhere in particular (posture steps).
    enum Target {
        case corner(Corner)
        case center
        case none

        func position(in bounds: NSRect) -> NSPoint? {
            switch self {
            case .corner(let corner): return corner.position(in: bounds)
            // Above the instruction text, which sits at the centre.
            case .center: return NSPoint(x: bounds.midX, y: bounds.midY + 160)
            case .none: return nil
            }
        }
    }

    func buildSteps() {
        steps = []
        let isCamera = detector?.trackingSource == .camera
        let corners: [Corner] = [.topLeft, .topRight, .bottomRight, .bottomLeft]

        // Camera: sit tall first, so the looking-around points are taken in good posture.
        if isCamera {
            steps.append(
                CalibrationStep(instruction: L("calibration.sitTall"), screenIndex: 0, target: .none, phase: .sitTall))
        }

        for screenIndex in 0..<NSScreen.screens.count {
            steps.append(
                CalibrationStep(
                    instruction: L("calibration.lookAtCenter"), screenIndex: screenIndex, target: .center,
                    phase: .lookAt))
            for corner in corners {
                steps.append(
                    CalibrationStep(
                        instruction: L("calibration.lookAtCorner", corner.name),
                        screenIndex: screenIndex,
                        target: .corner(corner),
                        phase: .lookAt
                    ))
            }
        }

        // Last, the person's own slouch: what the warnings are tuned to catch.
        if isCamera {
            steps.append(
                CalibrationStep(instruction: L("calibration.slouch"), screenIndex: 0, target: .none, phase: .slouch))
        }
    }

    /// Every analysed frame, for multi-frame capture and live framing advice.
    /// Detectors deliver it on the main thread.
    func observeCalibrationFrames(from detector: PostureDetector) {
        originalCalibrationCallback = detector.onCalibrationUpdate
        detector.onCalibrationUpdate = { [weak self] sample in
            MainActor.assumeIsolated { self?.calibrationFrameReceived(sample) }
        }
    }

    /// Space pressed: collect the next ~second of frames for this point.
    func captureCurrentPosition() {
        // Don't capture while waiting for detector connection
        guard !isWaitingForConnection, !isChoosingDesk, captureFrames == nil, currentStep < steps.count else {
            return
        }
        captureFrames = []
        correctionHint = nil
        updateStep()
    }

    func calibrationFrameReceived(_ sample: CalibrationSample) {
        updateFramingHint(for: sample)

        guard var frames = captureFrames else { return }
        frames.append(sample)
        captureFrames = frames
        if frames.count >= CalibrationCapture.framesPerPoint {
            finishCapture(frames)
        } else {
            updateStep()
        }
    }

    private func finishCapture(_ frames: [CalibrationSample]) {
        captureFrames = nil
        guard currentStep < steps.count else { return }
        let step = steps[currentStep]
        guard let sample = CalibrationCapture.combine(frames, phase: step.phase) else {
            updateStep()
            return
        }

        if step.phase == .slouch, slouchRetries < Self.maxSlouchRetries {
            let tall = capturedValues.first { sample in
                if case .camera(let camera) = sample { return camera.phase == .sitTall }
                return false
            }
            if !CalibrationCapture.isDistinctSlouch(sample, from: tall) {
                slouchRetries += 1
                correctionHint = L("calibration.slouchMore")
                updateStep()
                return
            }
        }

        capturedValues.append(sample)
        correctionHint = nil
        currentStep += 1
        updateStep()
    }

    /// Camera only: ask for the shoulders to be in view while they aren't.
    private func updateFramingHint(for sample: CalibrationSample) {
        guard case .camera(let camera) = sample else { return }
        let hint = camera.metrics?.headHeight == nil ? L("calibration.showShoulders") : nil
        guard hint != framingHint else { return }
        framingHint = hint
        if !isWaitingForConnection, !isChoosingDesk { updateStep() }
    }
}
