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
