import Foundation
import Testing

@testable import DorsoCore

@Suite("Slouch hours")
struct SlouchHoursTests {
    private func day(_ entries: [(hour: Int, total: Double, slouch: Double)]) -> DailyStats {
        var stats = DailyStats(date: Date(), totalSeconds: 0, slouchSeconds: 0, slouchCount: 0)
        for entry in entries {
            stats.add(entry.slouch, isSlouching: true, hour: entry.hour)
            stats.add(entry.total - entry.slouch, isSlouching: false, hour: entry.hour)
        }
        return stats
    }

    @Test func addFillsTheHourAndTheDay() {
        var stats = DailyStats(date: Date(), totalSeconds: 0, slouchSeconds: 0, slouchCount: 0)
        stats.add(30, isSlouching: true, hour: 15)
        stats.add(70, isSlouching: false, hour: 15)
        #expect(stats.totalSeconds == 100)
        #expect(stats.slouchSeconds == 30)
        #expect(stats.hourlyTotal?[15] == 100)
        #expect(stats.hourlySlouch?[15] == 30)
    }

    @Test func worstHourAcrossTheWeek() {
        let days = [
            day([(9, 3600, 300), (15, 3600, 2400)]),
            day([(9, 3600, 400), (15, 3600, 2000)]),
        ]
        #expect(SlouchHours.worstHour(for: days) == 15)
    }

    @Test func barelyTrackedHoursAreIgnored() {
        // One minute at 3 a.m., all slouched, says nothing.
        let days = [day([(3, 60, 60), (10, 3600, 600)])]
        #expect(SlouchHours.worstHour(for: days) == 10)
    }

    @Test func noSlouchingMeansNoWorstHour() {
        #expect(SlouchHours.worstHour(for: [day([(10, 3600, 0)])]) == nil)
    }

    @Test func historyFromBeforeHourlyTrackingIsSkipped() {
        let old = DailyStats(date: Date(), totalSeconds: 3600, slouchSeconds: 1800, slouchCount: 3)
        #expect(SlouchHours.ratios(for: [old]).isEmpty)
        #expect(SlouchHours.ratio(of: old, hour: 10) == nil)
    }

    @Test func oldHistoryStillDecodes() throws {
        let json = #"{"date":0,"totalSeconds":60,"slouchSeconds":10,"slouchCount":1}"#
        let stats = try JSONDecoder().decode(DailyStats.self, from: Data(json.utf8))
        #expect(stats.hourlyTotal == nil)
        #expect(stats.totalSeconds == 60)
    }
}
