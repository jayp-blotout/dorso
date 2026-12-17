import CoreGraphics
import Foundation
import Testing

@testable import DorsoCore

/// A seated person facing the camera, built from a few joint positions.
private struct Body {
    var nose = CGPoint(x: 0.5, y: 0.6)
    var leftEye = CGPoint(x: 0.45, y: 0.65)
    var rightEye = CGPoint(x: 0.55, y: 0.65)
    var leftShoulder = CGPoint(x: 0.3, y: 0.3)
    var rightShoulder = CGPoint(x: 0.7, y: 0.3)

    var frame: PoseFrame {
        PoseFrame(
            nose: nose, leftEye: leftEye, rightEye: rightEye,
            leftShoulder: leftShoulder, rightShoulder: rightShoulder,
            faceBox: CGRect(x: 0.42, y: 0.55, width: 0.16, height: 0.18), aspectRatio: 1)
    }
    var metrics: PoseMetrics { PoseMetrics(frame: frame) }

    /// Every joint moved together: what tilting the lid or moving the laptop does.
    func shifted(dx: CGFloat = 0, dy: CGFloat) -> Body {
        var body = self
        for path in [\Body.nose, \.leftEye, \.rightEye, \.leftShoulder, \.rightShoulder] {
            body[keyPath: path].x += dx
            body[keyPath: path].y += dy
        }
        return body
    }

    /// Everything scaled about the image centre: the camera moved closer or further.
    func scaled(_ factor: CGFloat) -> Body {
        var body = self
        for path in [\Body.nose, \.leftEye, \.rightEye, \.leftShoulder, \.rightShoulder] {
            body[keyPath: path].x = 0.5 + (body[keyPath: path].x - 0.5) * factor
            body[keyPath: path].y = 0.5 + (body[keyPath: path].y - 0.5) * factor
        }
        return body
    }
}

private func near(_ a: Double?, _ b: Double, _ tolerance: Double = 1e-6) -> Bool {
    guard let a else { return false }
    return abs(a - b) < tolerance
}

@Suite("PoseMetrics")
struct PoseMetricsTests {
    @Test func uprightValues() {
        let m = Body().metrics
        #expect(near(m.headHeight, 0.75))  // 0.3 above shoulders / 0.4 shoulder width
        #expect(near(m.headForward, 0.25))  // 0.1 eye span / 0.4
        #expect(near(m.headPitch, 0.5))  // 0.05 below eye line / 0.1
        #expect(near(m.shoulderTilt, 0))
    }

    @Test func slouchLowersHeadHeight() {
        var body = Body()
        body.nose.y = 0.52
        body.leftEye.y = 0.57
        body.rightEye.y = 0.57
        #expect((body.metrics.headHeight ?? 1) < 0.6)
    }

    @Test func lidTiltAndDistanceDoNotChangeBodyRelativeMetrics() {
        // The #113 complaint: reopening the lid at another angle shifts everything.
        let upright = Body().metrics
        for moved in [Body().shifted(dy: 0.12), Body().shifted(dx: -0.1, dy: -0.08), Body().scaled(1.3)] {
            let m = moved.metrics
            #expect(near(m.headHeight, upright.headHeight ?? 0, 1e-9))
            #expect(near(m.headForward, upright.headForward ?? 0, 1e-9))
            #expect(near(m.headPitch, upright.headPitch ?? 0, 1e-9))
        }
        // While the absolute nose height the old detector relied on moves a lot.
        #expect(abs((Body().shifted(dy: 0.12).metrics.noseY ?? 0) - (upright.noseY ?? 0)) > 0.1)
    }

    @Test func leaningInRaisesHeadForward() {
        var body = Body()
        body.leftEye.x = 0.435
        body.rightEye.x = 0.565
        #expect((body.metrics.headForward ?? 0) > 0.3)
    }

    @Test func raisedShoulderTilts() {
        var body = Body()
        body.rightShoulder.y = 0.36
        #expect(near(body.metrics.shoulderTilt, atan2(0.06, 0.4), 1e-6))
    }

    @Test func mirroredJointNamesGiveTheSameMetrics() {
        var mirrored = Body()
        swap(&mirrored.leftShoulder, &mirrored.rightShoulder)
        swap(&mirrored.leftEye, &mirrored.rightEye)
        #expect(mirrored.metrics == Body().metrics)
    }

    @Test func missingShouldersLeaveFaceMetricsOnly() {
        var frame = Body().frame
        frame.leftShoulder = nil
        let m = PoseMetrics(frame: frame)
        #expect(m.headHeight == nil)
        #expect(m.headForward == nil)
        #expect(m.headPitch != nil)
        #expect(m.noseY != nil)
    }

    @Test func aspectRatioIsCorrected() {
        // The same body in a 4:3 image: x is stored squeezed, metrics must not change.
        var frame = Body().frame
        let squeeze: (CGPoint?) -> CGPoint? = { $0.map { CGPoint(x: 0.5 + ($0.x - 0.5) * 0.75, y: $0.y) } }
        frame.nose = squeeze(frame.nose)
        frame.leftEye = squeeze(frame.leftEye)
        frame.rightEye = squeeze(frame.rightEye)
        frame.leftShoulder = squeeze(frame.leftShoulder)
        frame.rightShoulder = squeeze(frame.rightShoulder)
        frame.aspectRatio = 4.0 / 3.0
        let m = PoseMetrics(frame: frame)
        #expect(near(m.headHeight, 0.75, 1e-6))
        #expect(near(m.headForward, 0.25, 1e-6))
    }
}

@Suite("PostureAnalyzer")
struct PostureAnalyzerTests {
    private func slouched() -> Body {
        var body = Body()
        body.nose.y = 0.5
        body.leftEye.y = 0.55
        body.rightEye.y = 0.55
        return body
    }

    private func lookingAround() -> [PoseMetrics] {
        [-0.02, 0.02].flatMap { dy in [-0.03, 0.03].map { dx in Body().shifted(dx: dx, dy: dy).metrics } }
    }

    private func baseline(learnSlouch: Bool = true) -> SkeletonBaseline {
        let made = SkeletonBaseline.make(
            neutral: [Body().metrics], looking: lookingAround(),
            slouched: learnSlouch ? [slouched().metrics] : [])
        return made ?? SkeletonBaseline()
    }

    /// Feeds the same pose for `seconds` at 10 fps and returns the last assessment.
    private func hold(
        _ body: Body, for seconds: Double, in analyzer: inout PostureAnalyzer, from start: Double = 0
    ) -> PostureAnalyzer.Assessment {
        var last = PostureAnalyzer.Assessment(isBad: false, severity: 0, issue: nil, isStable: true)
        for i in 0..<Int(seconds * 10) { last = analyzer.assess(body.metrics, at: start + Double(i) / 10) }
        return last
    }

    @Test func baselineLearnsTheSlouch() {
        let b = baseline()
        #expect(b.hasShoulders)
        #expect(b.learnedSlouch)
        #expect(near(b.headHeight?.neutral, 0.75))
        #expect(b.headPitch?.slouched == nil)  // gaze is never learned as posture
    }

    @Test func uprightIsGoodAndStable() {
        var analyzer = PostureAnalyzer(baseline: baseline(), deadZone: 0.08)
        let result = hold(Body(), for: 2, in: &analyzer)
        #expect(result.isBad == false)
        #expect(result.isStable)
    }

    @Test func learnedSlouchIsBadWithHeadDropped() {
        var analyzer = PostureAnalyzer(baseline: baseline(), deadZone: 0.08)
        let result = hold(slouched(), for: 2, in: &analyzer)
        #expect(result.isBad)
        #expect(result.issue == .headDropped)
        #expect(result.severity > 0.9)
    }

    @Test func lidTiltAfterCalibrationIsNotASlouch() {
        var analyzer = PostureAnalyzer(baseline: baseline(), deadZone: 0.08)
        let result = hold(Body().shifted(dy: -0.15), for: 2, in: &analyzer)
        #expect(result.isBad == false)
    }

    @Test func worksWithoutALearnedSlouch() {
        var analyzer = PostureAnalyzer(baseline: baseline(learnSlouch: false), deadZone: 0.08)
        #expect(hold(Body(), for: 1, in: &analyzer).isBad == false)
        #expect(hold(slouched(), for: 2, in: &analyzer, from: 1).isBad)
    }

    @Test func hysteresisKeepsAHalfRecoveredSlouchBad() {
        let b = baseline()
        var analyzer = PostureAnalyzer(baseline: b, deadZone: 0.08)
        _ = hold(slouched(), for: 2, in: &analyzer)
        // Back to just inside the entry threshold, but not past the 70% exit line.
        let limits = analyzer.thresholds(for: .headHeight)
        let enter = limits?.enter ?? 0
        // The whole head sinks (nose and eyes together); moving only the nose
        // would be the head pitching, which reads as looking down.
        let drop = CGFloat(enter * 0.85 * 0.4)  // deviation 0.85 × enter, in shoulder widths
        var partial = Body()
        partial.nose.y -= drop
        partial.leftEye.y -= drop
        partial.rightEye.y -= drop
        #expect(hold(partial, for: 2, in: &analyzer, from: 2).isBad)
        // From good, the same pose is not enough to enter.
        var fresh = PostureAnalyzer(baseline: b, deadZone: 0.08)
        #expect(hold(partial, for: 2, in: &fresh).isBad == false)
    }

    @Test func leaningInIsReported() {
        var analyzer = PostureAnalyzer(baseline: baseline(), deadZone: 0.08)
        var body = Body()
        body.leftEye.x = 0.43
        body.rightEye.x = 0.57
        let result = hold(body, for: 2, in: &analyzer)
        #expect(result.issue == .leaningIn)
    }

    @Test func unevenShouldersAreReportedEitherWay() {
        for dy: CGFloat in [0.07, -0.07] {
            var analyzer = PostureAnalyzer(baseline: baseline(), deadZone: 0.08)
            var body = Body()
            body.rightShoulder.y += dy
            body.nose.y += dy / 2  // shoulder line moves under the nose too
            #expect(hold(body, for: 2, in: &analyzer).issue == .shouldersUneven)
        }
    }

    /// Head pitched well down, as when writing: nose drops toward the eye line's
    /// far side and toward the shoulders.
    private func writing() -> Body {
        var body = Body()
        body.nose.y = 0.52
        body.leftEye.y = 0.62
        body.rightEye.y = 0.62
        return body
    }

    @Test func lookingDownToWriteIsNotASlouch() {
        // Issue #84: the nose drop from pitching the head down is not a slouch.
        var analyzer = PostureAnalyzer(baseline: baseline(), deadZone: 0.08)
        #expect(hold(writing(), for: 10, in: &analyzer).isBad == false)
    }

    @Test func sustainedLookingDownBecomesAGentleNudge() {
        var analyzer = PostureAnalyzer(baseline: baseline(), deadZone: 0.08)
        analyzer.lookingDownGrace = 5
        let result = hold(writing(), for: 8, in: &analyzer)
        #expect(result.isBad)
        #expect(result.issue == .lookingDown)
        #expect(result.severity <= 0.4)
    }

    @Test func briefSpikeIsSmoothedAway() {
        var analyzer = PostureAnalyzer(baseline: baseline(), deadZone: 0.08)
        _ = hold(Body(), for: 2, in: &analyzer)
        let spike = analyzer.assess(slouched().metrics, at: 2.0)
        #expect(spike.isBad == false)
    }

    @Test func strictSettingWarnsSoonerThanRelaxed() {
        let strict = PostureAnalyzer(baseline: baseline(), deadZone: 0).thresholds(for: .headHeight)?.enter ?? 0
        let relaxed = PostureAnalyzer(baseline: baseline(), deadZone: 0.4).thresholds(for: .headHeight)?.enter ?? 0
        #expect(strict < relaxed)
    }
}

@Suite("Resting and setup changes")
struct RestingAndSetupTests {
    private func baseline() -> SkeletonBaseline {
        var slouch = Body()
        slouch.nose.y = 0.5
        slouch.leftEye.y = 0.55
        slouch.rightEye.y = 0.55
        return SkeletonBaseline.make(neutral: [Body().metrics], looking: [Body().metrics], slouched: [slouch.metrics])
            ?? SkeletonBaseline()
    }

    @Test func lyingOnOneSideNeverWarns() {
        var analyzer = PostureAnalyzer(baseline: baseline(), deadZone: 0.08)
        // Whole body rotated ~60°: shoulders and eyes far from level.
        let angle = 1.05
        func rotate(_ p: CGPoint) -> CGPoint {
            let dx = Double(p.x - 0.5)
            let dy = Double(p.y - 0.5)
            return CGPoint(x: 0.5 + dx * cos(angle) - dy * sin(angle), y: 0.5 + dx * sin(angle) + dy * cos(angle))
        }
        var lying = Body()
        lying.nose = rotate(lying.nose)
        lying.leftEye = rotate(lying.leftEye)
        lying.rightEye = rotate(lying.rightEye)
        lying.leftShoulder = rotate(lying.leftShoulder)
        lying.rightShoulder = rotate(lying.rightShoulder)
        var last = analyzer.assess(lying.metrics, at: 0)
        for i in 1..<30 { last = analyzer.assess(lying.metrics, at: Double(i) / 10) }
        #expect(last.isBad == false)
    }

    @Test func endlessWarningFromAMovedPositionBecomesSetupChanged() {
        var analyzer = PostureAnalyzer(baseline: baseline(), deadZone: 0.08)
        analyzer.setupSuspicionTime = 5
        // Head dropped relative to the shoulders and the whole body far lower in the frame.
        var moved = Body().shifted(dy: -0.25)
        moved.nose.y -= 0.08
        moved.leftEye.y -= 0.08
        moved.rightEye.y -= 0.08
        var last = analyzer.assess(moved.metrics, at: 0)
        #expect(last.issue == .headDropped)
        for i in 1...70 { last = analyzer.assess(moved.metrics, at: Double(i) / 10) }
        #expect(last.issue == .setupChanged)
        #expect(last.severity == 0)  // card, but no blur
    }

    @Test func aRealSlouchInPlaceStaysASlouch() {
        var analyzer = PostureAnalyzer(baseline: baseline(), deadZone: 0.08)
        analyzer.setupSuspicionTime = 5
        var slouch = Body()
        slouch.nose.y = 0.5
        slouch.leftEye.y = 0.55
        slouch.rightEye.y = 0.55
        var last = analyzer.assess(slouch.metrics, at: 0)
        for i in 1...70 { last = analyzer.assess(slouch.metrics, at: Double(i) / 10) }
        #expect(last.issue == .headDropped)
    }

    @Test func setupChangedTimeIsNotCountedAsSlouching() {
        var state = PostureMonitoringState()
        state.isCurrentlySlouching = true
        state.currentIssue = .setupChanged
        let reading = PostureReading(timestamp: Date(), isBadPosture: true, severity: 0, issue: .setupChanged)
        let result = PostureEngine.processReading(reading, state: state, config: PostureConfig())
        #expect(result.effects.contains(.trackAnalytics(interval: 0.1, isSlouching: false)))
    }
}
