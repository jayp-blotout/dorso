import Foundation
import Testing

@testable import DorsoCore

@Suite("Decisive blur")
struct DecisiveBlurTests {
    @MainActor @Test func noWarningMeansNoBlur() {
        #expect(AppDelegate.decisiveBlur(0) == 0)
    }

    @MainActor @Test func anyWarningStartsClearlyBlurred() {
        #expect(AppDelegate.decisiveBlur(0.01) >= AppDelegate.minimumWarningBlur)
    }

    @MainActor @Test func stillScalesWithSeverityAndCaps() {
        #expect(AppDelegate.decisiveBlur(0.5) < AppDelegate.decisiveBlur(0.9))
        #expect(AppDelegate.decisiveBlur(1) == 1)
        #expect(AppDelegate.decisiveBlur(3) == 1)
    }
}

@Suite("Coaching messages")
struct CoachingMessageTests {
    @Test func everyIssueHasItsOwnTitleAndHint() {
        let titles = PostureIssue.allCases.map { CoachingMessage.issue($0).title }
        let hints = PostureIssue.allCases.map { CoachingMessage.issue($0).hint }
        #expect(Set(titles).count == PostureIssue.allCases.count)
        #expect(Set(hints).count == PostureIssue.allCases.count)
        // A missing key comes back as the key itself.
        #expect(titles.allSatisfy { !$0.hasPrefix("coaching.") })
        #expect(hints.allSatisfy { !$0.hasPrefix("coaching.") })
    }

    @Test func recoveredAndAwayAreLocalized() {
        for message in [CoachingMessage.recovered, .away] {
            #expect(!message.title.hasPrefix("coaching."))
            #expect(!message.hint.hasPrefix("coaching."))
        }
    }
}

@Suite("Dim warning")
struct DimWarningTests {
    @Test func dimIsAnOverlayModeWithoutColour() {
        #expect(WarningMode.dim.usesWarningOverlay)
        #expect(WarningMode.dim.hasWarningColor == false)
        #expect(WarningMode.glow.hasWarningColor)
    }

    @Test func dimIsLocalized() {
        #expect(!WarningMode.dim.displayName.hasPrefix("warningMode."))
    }

    @Test func decodesAlongsideTheOriginalModes() throws {
        let data = try JSONEncoder().encode(WarningMode.dim)
        #expect(try JSONDecoder().decode(WarningMode.self, from: data) == .dim)
    }
}

@Suite("Stand-up card")
struct StandUpCardTests {
    @Test func saysHowLongAndTimesOut() {
        let message = CoachingMessage.standUp(minutes: 47)
        #expect(message.hint.contains("47"))
        #expect(!message.title.hasPrefix("coaching."))
        #expect(message.autoHideDelay != nil)
    }

    @Test func warningsStayUntilFixed() {
        #expect(CoachingMessage.issue(.headDropped).autoHideDelay == nil)
        #expect(CoachingMessage.away.autoHideDelay == nil)
        #expect(CoachingMessage.recovered.autoHideDelay != nil)
    }
}

@Suite("Reset suggestion")
struct ResetSuggestionTests {
    @Test func isLocalizedAndTimesOut() {
        #expect(!CoachingMessage.resetSuggestion.title.hasPrefix("coaching."))
        #expect(!CoachingMessage.resetSuggestion.hint.hasPrefix("coaching."))
        #expect(CoachingMessage.resetSuggestion.autoHideDelay != nil)
    }

    @Test func resetStringsAreLocalized() {
        for key in [
            "reset.title", "reset.chinTucks", "reset.chinTucks.detail", "reset.chinTucks.detail.counting",
            "reset.shouldersBack", "reset.shouldersBack.detail", "reset.sitTall", "reset.sitTall.detail",
            "reset.done", "reset.done.detail", "reset.skip", "common.done", "menu.reset",
        ] {
            #expect(L(key) != key, "missing \(key)")
        }
    }
}
