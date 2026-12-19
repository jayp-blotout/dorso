import CoreGraphics
import Foundation
import Testing

@testable import DorsoCore

private let posix = Locale(identifier: "en_US_POSIX")

private func baseSnapshot(tuned: Set<PoseMetric> = []) -> TuningSnapshot {
    let baseline = LiveViewFixtures.baseline
    let base = PersonalTuningEngine.baseLimits(baseline, deadZone: 0.03)
    var limits = PersonalTuningEngine.derive(base: base, tuning: nil, baseline: baseline)
    for metric in tuned {
        guard let limit = limits[metric] else { continue }
        limits[metric] = EffectiveLimit(
            enter: limit.enter, full: limit.full, isTuned: true, clamped: false, conflicted: false)
    }
    return TuningSnapshot(baseline: baseline, limits: limits, samples: [], isEnabled: true, lastResult: nil)
}

@Suite("Live metric formatting")
struct LiveMetricFormatterTests {
    @Test func atTheLimitFillsToTheTickAndIsRed() throws {
        let snapshot = baseSnapshot()
        let enter = try #require(snapshot.limits[.headHeight]?.enter)
        // A hair past the limit, so floating-point rounding can't land it just short.
        let metrics = PoseMetrics(headHeight: 0.5 - enter - 1e-9)
        let display = LiveMetricFormatter.display(.headHeight, metrics: metrics, snapshot: snapshot, locale: posix)
        #expect(abs((display.fill ?? 0) - LiveMetricFormatter.tickPosition) < 1e-6)
        #expect(display.tone == .red)
        #expect(display.value == String(format: "-%.1f%%", enter * 100))
        #expect(display.limit == String(format: "%.0f%%", enter * 100))
    }

    @Test func goodDirectionDoesNotFill() {
        let display = LiveMetricFormatter.display(
            .headHeight, metrics: PoseMetrics(headHeight: 0.6), snapshot: baseSnapshot(), locale: posix)
        #expect(display.fill == 0)
        #expect(display.tone == .normal)
        #expect(display.value == "+10.0%")
    }

    @Test func tonesFollowTheRatio() {
        #expect(LiveMetricFormatter.tone(ratio: 0.2) == .normal)
        #expect(LiveMetricFormatter.tone(ratio: 0.6) == .amber)
        #expect(LiveMetricFormatter.tone(ratio: 1.4) == .red)
    }

    @Test func fillIsCapped() {
        let display = LiveMetricFormatter.display(
            .headForward, metrics: PoseMetrics(headForward: 2), snapshot: baseSnapshot(), locale: posix)
        #expect(display.fill == 1)
    }

    @Test func shoulderTiltIsInDegrees() {
        let display = LiveMetricFormatter.display(
            .shoulderTilt, metrics: PoseMetrics(shoulderTilt: -.pi / 36), snapshot: baseSnapshot(), locale: posix)
        #expect(display.value == "5.0°")
        #expect(display.limit?.hasSuffix("°") == true)
    }

    @Test func headRollIsDisplayOnly() {
        let display = LiveMetricFormatter.display(
            .headRoll, metrics: PoseMetrics(headRoll: .pi / 18), snapshot: baseSnapshot(), locale: posix)
        #expect(display.value == "10.0°")
        #expect(display.limit == nil)
        #expect(display.fill == nil)
        #expect(display.isTuned == false)
    }

    @Test func dashWithoutValueOrBaseline() {
        let missing = LiveMetricFormatter.display(.headForward, metrics: nil, snapshot: baseSnapshot(), locale: posix)
        #expect(missing.value == LiveMetricFormatter.placeholder)
        #expect(missing.limit != nil)
        let empty = TuningSnapshot(baseline: nil, limits: [:], samples: [], isEnabled: true, lastResult: nil)
        let noBaseline = LiveMetricFormatter.display(
            .headHeight, metrics: PoseMetrics(headHeight: 0.4), snapshot: empty, locale: posix)
        #expect(noBaseline.value == LiveMetricFormatter.placeholder)
        #expect(noBaseline.fill == nil)
        let roll = LiveMetricFormatter.display(.headRoll, metrics: nil, snapshot: empty, locale: posix)
        #expect(roll.value == LiveMetricFormatter.placeholder)
    }

    @Test func headPitchIsNeverTuned() {
        let snapshot = baseSnapshot(tuned: [.headForward, .headPitch])
        let metrics = PoseMetrics(headForward: 0.3, headPitch: 0.4)
        #expect(LiveMetricFormatter.display(.headForward, metrics: metrics, snapshot: snapshot).isTuned)
        #expect(LiveMetricFormatter.display(.headPitch, metrics: metrics, snapshot: snapshot).isTuned == false)
        #expect(LiveMetricFormatter.display(.headHeight, metrics: metrics, snapshot: snapshot).isTuned == false)
    }
}

@Suite("Live overlay geometry")
struct LiveOverlayGeometryTests {
    @Test func letterboxesLikeResizeAspect() {
        let fits = LiveOverlayGeometry.videoRect(in: CGSize(width: 800, height: 600), aspectRatio: 4.0 / 3.0)
        #expect(fits == CGRect(x: 0, y: 0, width: 800, height: 600))
        let wide = LiveOverlayGeometry.videoRect(in: CGSize(width: 1000, height: 600), aspectRatio: 4.0 / 3.0)
        #expect(wide == CGRect(x: 100, y: 0, width: 800, height: 600))
        let tall = LiveOverlayGeometry.videoRect(in: CGSize(width: 400, height: 600), aspectRatio: 4.0 / 3.0)
        #expect(tall == CGRect(x: 0, y: 150, width: 400, height: 300))
        #expect(LiveOverlayGeometry.videoRect(in: .zero, aspectRatio: 4.0 / 3.0) == .zero)
    }

    @Test func mirrorsAndFlipsY() {
        let rect = CGRect(x: 10, y: 20, width: 400, height: 300)
        let point = CGPoint(x: 0.25, y: 0.75)
        #expect(LiveOverlayGeometry.viewPoint(point, in: rect, mirrored: true) == CGPoint(x: 310, y: 95))
        #expect(LiveOverlayGeometry.viewPoint(point, in: rect, mirrored: false) == CGPoint(x: 110, y: 95))
    }

    @Test func calibratedNoseSitsAboveTheShoulders() throws {
        let left = CGPoint(x: 0.35, y: 0.35)
        let right = CGPoint(x: 0.65, y: 0.35)
        let square = try #require(
            LiveOverlayGeometry.calibratedNose(
                leftShoulder: left, rightShoulder: right, headHeight: 0.5, aspectRatio: 1))
        #expect(abs(square.x - 0.5) < 1e-9 && abs(square.y - 0.5) < 1e-9)
        let video = try #require(
            LiveOverlayGeometry.calibratedNose(
                leftShoulder: right, rightShoulder: left, headHeight: 0.5, aspectRatio: 4.0 / 3.0))
        #expect(abs(video.x - 0.5) < 1e-9 && abs(video.y - 0.55) < 1e-9)
        #expect(
            LiveOverlayGeometry.calibratedNose(leftShoulder: left, rightShoulder: left, headHeight: 0.5, aspectRatio: 1)
                == nil)
    }

    @Test func outlineNeedsShouldersAndABaseline() {
        let frame = LiveViewFixtures.frame(time: 0).pose
        let size = CGSize(width: 640, height: 480)
        let withBaseline = LiveOverlayGeometry.make(frame: frame, baseline: LiveViewFixtures.baseline, size: size)
        #expect(withBaseline.calibratedNose != nil)
        #expect(withBaseline.neck == CGPoint(x: 320, y: 312))
        #expect(LiveOverlayGeometry.make(frame: frame, baseline: nil, size: size).calibratedNose == nil)
        var noShoulders = frame
        noShoulders.leftShoulder = nil
        let geometry = LiveOverlayGeometry.make(frame: noShoulders, baseline: LiveViewFixtures.baseline, size: size)
        #expect(geometry.neck == nil && geometry.calibratedNose == nil && geometry.nose != nil)
    }
}

@Suite("Live sample capture")
struct LiveSampleCollectorTests {
    @Test func finishesWhenFramesSpanASecond() {
        var collector = LiveSampleCollector(kind: .shouldWarn)
        var last: LiveSampleCollector.Step?
        for index in 0...9 {
            last = collector.ingest(LiveViewFixtures.frame(time: 5 + Double(index) * 0.1))
            guard case .collecting = last else {
                Issue.record("finished early at \(index)")
                return
            }
        }
        #expect(abs(collector.progress - 0.9) < 1e-9)
        let step = collector.ingest(LiveViewFixtures.frame(time: 6))
        #expect(
            step
                == .finished(
                    PoseMetrics.median(of: Array(repeating: LiveViewFixtures.frame(time: 0).metrics!, count: 11))))
    }

    @Test func tooFewFramesKeepsCollecting() {
        var collector = LiveSampleCollector(kind: .isFine)
        _ = collector.ingest(LiveViewFixtures.frame(time: 0))
        #expect(collector.ingest(LiveViewFixtures.frame(time: 2)) == .collecting(progress: 1))
    }

    @Test func losingThePersonStartsOver() {
        var collector = LiveSampleCollector(kind: .shouldWarn)
        _ = collector.ingest(LiveViewFixtures.frame(time: 0))
        _ = collector.ingest(LiveViewFixtures.frame(time: 0.5))
        #expect(collector.ingest(LiveViewFixtures.frame(time: 0.6, person: false)) == .lostPerson)
        #expect(collector.samples.isEmpty)
        #expect(collector.progress == 0)
    }
}

@Suite("Live view copy")
struct LiveViewCopyTests {
    @Test func everyResultHasAnHonestLine() {
        let results: [TuningResult] = [
            .saved(metric: .headForward, old: 0.08, new: 0.06, clamped: false),
            .saved(metric: .headForward, old: 0.08, new: 0.06, clamped: true),
            .saved(metric: .headForward, old: 0.08, new: 0.1, clamped: true),
            .alreadyPast(metric: .headHeight), .alreadyWithin,
            .refused(.indistinguishable), .refused(.lookingDown), .refused(.noSkeleton),
            .conflict(with: UUID()), .recalibrateSuggested(.setupMoved), .recalibrateSuggested(.manyConflicts),
            .sampleRemoved, .reset,
        ]
        let texts = results.map(LiveViewCopy.result)
        for text in texts {
            #expect(!text.hasPrefix("live."))
            #expect(!text.contains("%@"))
        }
        #expect(Set(texts).count == texts.count)
        #expect(LiveViewCopy.suggestsRecalibration(.recalibrateSuggested(.baselineStale)))
        #expect(LiveViewCopy.suggestsRecalibration(.alreadyWithin) == false)
    }

    @Test func savedHintOnlyAfterSavedFine() {
        let saved = TuningResult.saved(metric: .headForward, old: 0.08, new: 0.1, clamped: false)
        #expect(LiveViewCopy.savedHint(saved, kind: .isFine).map { !$0.hasPrefix("live.") } == true)
        #expect(LiveViewCopy.savedHint(saved, kind: .shouldWarn) == nil)
        #expect(LiveViewCopy.savedHint(.alreadyWithin, kind: .isFine) == nil)
        #expect(LiveViewCopy.savedHint(saved, kind: nil) == nil)
    }

    @Test func recalibrateBlockOnlyWithoutSkeleton() {
        let calibrated = baseSnapshot()
        let bare = TuningSnapshot(baseline: nil, limits: [:], samples: [], isEnabled: true, lastResult: nil)
        let others: [LiveViewAvailability] = [
            .startingCamera, .paused(.away), .paused(.timed), .disabled, .calibrating, .airPods,
            .live(hasSkeleton: true),
        ]
        for availability in others {
            #expect(!LiveViewCopy.needsSkeleton(availability, snapshot: calibrated))
        }
        #expect(LiveViewCopy.needsSkeleton(.live(hasSkeleton: false), snapshot: calibrated))
        #expect(LiveViewCopy.needsSkeleton(.paused(.away), snapshot: bare))
    }

    @Test func metricNamesResolve() {
        for row in LiveMetric.allCases {
            #expect(!LiveViewCopy.name(row).hasPrefix("live."))
        }
    }

    /// Missing keys render raw, so every Live view key must exist in all 7 locales.
    @Test func liveKeysExistInEveryLocale() throws {
        let bundle = Bundle.module
        var keysByLocale: [String: Set<String>] = [:]
        for locale in ["en", "de", "es", "fa", "fr", "ja", "zh-Hans"] {
            let url = try #require(
                bundle.url(
                    forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: locale))
            let dict = try #require(NSDictionary(contentsOf: url) as? [String: String])
            keysByLocale[locale] = Set(dict.keys.filter { $0.hasPrefix("live.") || $0 == "menu.liveView" })
        }
        #expect(keysByLocale.count == 7)
        let english = try #require(keysByLocale["en"])
        #expect(english.count > 50)
        for (locale, keys) in keysByLocale {
            #expect(keys == english, "\(locale)")
        }
    }
}
