import CoreGraphics
import Testing

@testable import DorsoCore

@Suite("CalibrationCapture")
struct CalibrationCaptureTests {
    private func cameraFrame(noseY: CGFloat, headHeight: Double? = 0.75, faceWidth: CGFloat? = 0.2) -> CalibrationSample
    {
        .camera(
            CameraCalibrationSample(
                noseY: noseY, faceWidth: faceWidth,
                metrics: PoseMetrics(headHeight: headHeight, headForward: 0.25, shoulderTilt: 0, headPitch: 0.5)))
    }

    @Test func medianIgnoresAOneFrameTwitch() {
        let frames = [0.60, 0.61, 0.59, 0.20, 0.60, 0.61, 0.60, 0.59].map { cameraFrame(noseY: $0) }
        guard case .camera(let sample)? = CalibrationCapture.combine(frames, phase: .lookAt) else {
            Issue.record("expected a camera sample")
            return
        }
        #expect(abs(sample.noseY - 0.60) < 0.006)
        #expect(sample.phase == .lookAt)
        #expect(sample.metrics?.headHeight == 0.75)
    }

    @Test func keepsThePhase() {
        guard case .camera(let sample)? = CalibrationCapture.combine([cameraFrame(noseY: 0.5)], phase: .slouch) else {
            Issue.record("expected a camera sample")
            return
        }
        #expect(sample.phase == .slouch)
    }

    @Test func framesWithoutMetricsGiveNoMetrics() {
        let frames: [CalibrationSample] = [.camera(CameraCalibrationSample(noseY: 0.5, faceWidth: nil))]
        guard case .camera(let sample)? = CalibrationCapture.combine(frames, phase: .lookAt) else {
            Issue.record("expected a camera sample")
            return
        }
        #expect(sample.metrics == nil)
        #expect(sample.faceWidth == nil)
    }

    @Test func airPodsMedians() {
        let frames: [CalibrationSample] = [0.1, 0.12, 0.9, 0.11, 0.1].map {
            .airPods(AirPodsCalibrationSample(pitch: $0, roll: 0, yaw: 0))
        }
        guard case .airPods(let sample)? = CalibrationCapture.combine(frames, phase: .lookAt) else {
            Issue.record("expected an AirPods sample")
            return
        }
        #expect(sample.pitch == 0.11)
    }

    @Test func emptyCaptureGivesNothing() {
        #expect(CalibrationCapture.combine([], phase: .lookAt) == nil)
    }

    @Test func slouchMustDifferFromSittingTall() {
        let tall = cameraFrame(noseY: 0.6, headHeight: 0.75)
        #expect(CalibrationCapture.isDistinctSlouch(cameraFrame(noseY: 0.5, headHeight: 0.55), from: tall))
        #expect(CalibrationCapture.isDistinctSlouch(cameraFrame(noseY: 0.6, headHeight: 0.74), from: tall) == false)
    }

    @Test func slouchCannotBeJudgedWithoutShouldersSoItIsAccepted() {
        let tall = cameraFrame(noseY: 0.6, headHeight: nil)
        #expect(CalibrationCapture.isDistinctSlouch(cameraFrame(noseY: 0.6, headHeight: nil), from: tall))
        #expect(CalibrationCapture.isDistinctSlouch(cameraFrame(noseY: 0.6), from: nil))
    }
}

@Suite("Camera calibration data")
struct CameraCalibrationDataTests {
    private func sample(_ noseY: CGFloat, headHeight: Double, phase: CalibrationPhase) -> CalibrationSample {
        .camera(
            CameraCalibrationSample(
                noseY: noseY, faceWidth: 0.2,
                metrics: PoseMetrics(headHeight: headHeight, headForward: 0.25, shoulderTilt: 0, headPitch: 0.5),
                phase: phase))
    }

    private var fullCalibration: [CalibrationSample] {
        [sample(0.62, headHeight: 0.75, phase: .sitTall)]
            + [0.60, 0.64, 0.66, 0.56, 0.58].map { sample($0, headHeight: 0.75, phase: .lookAt) }
            + [sample(0.30, headHeight: 0.52, phase: .slouch)]
    }

    @Test func learnsTheSkeletonAndTheSlouch() {
        let data = CameraPostureDetector().createCalibrationData(from: fullCalibration) as? CameraCalibrationData
        #expect(data?.skeleton?.learnedSlouch == true)
        #expect(data?.skeleton?.headHeight?.neutral == 0.75)
    }

    @Test func slouchDoesNotStretchTheNoseHeightRange() {
        let data = CameraPostureDetector().createCalibrationData(from: fullCalibration) as? CameraCalibrationData
        #expect(data?.badPostureY == 0.56)  // the lowest working position, not the 0.30 slouch
        #expect(data?.goodPostureY == 0.66)
    }

    @Test func withoutShouldersThereIsNoSkeleton() {
        let samples: [CalibrationSample] = [0.60, 0.64, 0.66, 0.56].map {
            .camera(
                CameraCalibrationSample(
                    noseY: $0, faceWidth: 0.2, metrics: PoseMetrics(headPitch: 0.5, noseY: Double($0))))
        }
        let data = CameraPostureDetector().createCalibrationData(from: samples) as? CameraCalibrationData
        #expect(data != nil)
        #expect(data?.skeleton == nil)
    }
}
