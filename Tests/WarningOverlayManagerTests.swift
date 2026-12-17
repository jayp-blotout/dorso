import XCTest

@testable import DorsoCore

final class WarningOverlayManagerTests: XCTestCase {

    private func advance(_ manager: WarningOverlayManager, seconds: TimeInterval, fps: Double = 60) {
        for _ in 0..<Int(seconds * fps) { manager.advance(by: 1 / fps) }
    }

    // MARK: - Initial State Tests

    func testInitialState() {
        let manager = WarningOverlayManager()
        XCTAssertEqual(manager.currentIntensity, 0.0)
        XCTAssertEqual(manager.targetIntensity, 0.0)
        XCTAssertTrue(manager.isSettled)
        XCTAssertEqual(manager.mode, .glow)
        XCTAssertTrue(manager.windows.isEmpty)
        XCTAssertTrue(manager.overlayViews.isEmpty)
    }

    // MARK: - Mode Tests

    func testModeCanBeSetToAllValues() {
        let manager = WarningOverlayManager()
        for mode in WarningMode.allCases {
            manager.mode = mode
            XCTAssertEqual(manager.mode, mode)
        }
    }

    // MARK: - Ramp-Up

    func testRampUpStartsGentlyThenReachesTarget() {
        let manager = WarningOverlayManager()
        manager.targetIntensity = 1.0

        manager.advance(by: 1 / 60)
        XCTAssertGreaterThan(manager.currentIntensity, 0)
        XCTAssertLessThan(manager.currentIntensity, 0.05)
        XCTAssertFalse(manager.isSettled)

        advance(manager, seconds: 1.0)
        XCTAssertEqual(manager.currentIntensity, 1.0, accuracy: 0.0001)
        XCTAssertTrue(manager.isSettled)
    }

    func testRampUpDoesNotOvershootTarget() {
        let manager = WarningOverlayManager()
        manager.targetIntensity = 0.03
        for _ in 0..<120 {
            manager.advance(by: 1 / 60)
            XCTAssertLessThanOrEqual(manager.currentIntensity, 0.03 + 0.002)
        }
        XCTAssertEqual(manager.currentIntensity, 0.03, accuracy: 0.0001)
    }

    // MARK: - Ramp-Down

    func testRampDownClearsWithinAFifthOfASecond() {
        let manager = WarningOverlayManager()
        manager.reset(to: 1.0)
        manager.targetIntensity = 0.0

        advance(manager, seconds: 0.2)

        XCTAssertLessThan(manager.currentIntensity, 0.03)
    }

    func testRampDownToNonZeroTargetStopsThere() {
        let manager = WarningOverlayManager()
        manager.reset(to: 1.0)
        manager.targetIntensity = 0.4

        advance(manager, seconds: 1.0)

        XCTAssertEqual(manager.currentIntensity, 0.4, accuracy: 0.0001)
    }

    // MARK: - Reset

    func testResetJumpsImmediatelyAndSettles() {
        let manager = WarningOverlayManager()
        manager.targetIntensity = 1.0
        advance(manager, seconds: 0.1)

        manager.reset(to: 0)

        XCTAssertEqual(manager.currentIntensity, 0)
        XCTAssertEqual(manager.targetIntensity, 0)
        XCTAssertTrue(manager.isSettled)
    }

    // MARK: - No-Op When Settled

    func testAdvanceIsNoOpWhenAtTarget() {
        for value: CGFloat in [0.0, 0.5, 1.0] {
            let manager = WarningOverlayManager()
            manager.reset(to: value)

            manager.advance(by: 1 / 60)

            XCTAssertEqual(manager.currentIntensity, value, accuracy: 0.0001)
            XCTAssertTrue(manager.isSettled)
        }
    }
}
