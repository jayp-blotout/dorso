import AVFoundation
import Foundation
import Vision
import os.log

private let log = OSLog(subsystem: "com.thelazydeveloper.dorso", category: "CameraDetector")

/// Stateless pieces of the camera detector: turning Vision results into a
/// pose, capping the camera's frame rate, and the original nose-height check.
enum CameraFrameAnalysis {
    /// Below this, Vision's joint guesses are too unreliable to measure from.
    static let jointConfidence: Float = 0.3

    /// Fastest the detector ever samples (while slouching). A camera left at its
    /// native ~30 fps captures and converts frames that are then thrown away.
    static let maxSamplingFrameRate: Double = 10

    /// Asks the camera to deliver no more frames than the detector can use.
    /// Low light may still slow it further, which keeps exposure working.
    static func capFrameRate(of device: AVCaptureDevice) {
        // Some cameras list fixed rates (30-30, 15-15) rather than one span, so take
        // the lowest rate any range allows that still reaches the sampling rate.
        let rate = device.activeFormat.videoSupportedFrameRateRanges
            .filter { $0.maxFrameRate >= maxSamplingFrameRate }
            .map { max(maxSamplingFrameRate, $0.minFrameRate) }
            .min()
        guard let rate else { return }
        do {
            try device.lockForConfiguration()
            device.activeVideoMinFrameDuration = CMTime(seconds: 1 / rate, preferredTimescale: 600)
            device.unlockForConfiguration()
            os_log(.info, log: log, "Capped camera at %.0f fps", rate)
        } catch {
            os_log(.error, log: log, "Could not cap camera frame rate: %{public}@", error.localizedDescription)
        }
    }

    /// Picks the person at the screen (widest shoulders, biggest face) from Vision's results.
    static func poseFrame(
        bodies: [VNHumanBodyPoseObservation],
        faces: [VNFaceObservation],
        aspectRatio: Double
    ) -> PoseFrame {
        func point(_ body: VNHumanBodyPoseObservation?, _ joint: VNHumanBodyPoseObservation.JointName) -> CGPoint? {
            guard let recognized = try? body?.recognizedPoint(joint), recognized.confidence > jointConfidence else {
                return nil
            }
            return recognized.location
        }
        func shoulderSpan(_ body: VNHumanBodyPoseObservation) -> CGFloat {
            guard let left = point(body, .leftShoulder), let right = point(body, .rightShoulder) else { return 0 }
            return abs(right.x - left.x)
        }
        let body = bodies.max { shoulderSpan($0) < shoulderSpan($1) }
        let face = faces.max { $0.boundingBox.width < $1.boundingBox.width }
        return PoseFrame(
            nose: point(body, .nose),
            leftEye: point(body, .leftEye),
            rightEye: point(body, .rightEye),
            leftShoulder: point(body, .leftShoulder),
            rightShoulder: point(body, .rightShoulder),
            faceBox: face?.boundingBox,
            aspectRatio: aspectRatio
        )
    }

    /// The original nose-height check, for calibrations without a skeleton and
    /// frames where the shoulders are out of view.
    static func noseHeightReading(
        smoothedY: CGFloat,
        faceWidth currentFaceWidth: CGFloat,
        calibration: CameraCalibrationData,
        deadZone: CGFloat,
        wasSlouching isCurrentlySlouching: Bool
    ) -> PostureReading {

        // Vertical position detection (slouching down)
        let slouchAmount = calibration.badPostureY - smoothedY
        let deadZoneThreshold = deadZone * calibration.postureRange

        let enterThreshold = deadZoneThreshold
        let exitThreshold = deadZoneThreshold * 0.7
        let threshold = isCurrentlySlouching ? exitThreshold : enterThreshold

        var isBadPosture = slouchAmount > threshold

        // Forward-head detection (moving closer to screen)
        let forwardHeadThreshold = 1.0 + max(CameraCalibrationData.forwardHeadBaseThreshold, deadZone)
        var forwardHeadSeverity: Double = 0.0

        if calibration.neutralFaceWidth > 0 && currentFaceWidth > 0 {
            let ratio = currentFaceWidth / calibration.neutralFaceWidth
            if ratio > forwardHeadThreshold {
                isBadPosture = true
                let sizeExcess = ratio - forwardHeadThreshold
                forwardHeadSeverity = min(
                    1.0, max(0.0, Double(sizeExcess / CameraCalibrationData.forwardHeadSeverityRange)))
            }
        }

        // Calculate combined severity
        var severity: Double = 0.0
        var verticalSeverity: Double = 0.0

        if isBadPosture {
            let pastDeadZone = slouchAmount - deadZoneThreshold
            let remainingRange = max(0.01, calibration.postureRange - deadZoneThreshold)
            verticalSeverity = Double(min(1.0, max(0.0, pastDeadZone / remainingRange)))

            severity = max(verticalSeverity, forwardHeadSeverity)

            // Ensure minimum severity when forward-head posture is detected
            if forwardHeadSeverity > 0 && severity < CameraCalibrationData.forwardHeadMinSeverity {
                severity = CameraCalibrationData.forwardHeadMinSeverity
            }
        }

        let issue: PostureIssue? =
            isBadPosture ? (forwardHeadSeverity > verticalSeverity ? .leaningIn : .headDropped) : nil
        return PostureReading(timestamp: Date(), isBadPosture: isBadPosture, severity: severity, issue: issue)
    }
}
