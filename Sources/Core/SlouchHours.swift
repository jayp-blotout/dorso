import Foundation

/// When in the day someone slouches, from hourly analytics.
enum SlouchHours {
    /// Hours with less tracking than this say nothing reliable.
    static let minimumTracked: TimeInterval = 10 * 60

    /// Share of tracked time spent slouching, per hour (0-23), across `days`.
    /// Hours without enough tracking are left out.
    static func ratios(for days: [DailyStats], minimumTracked: TimeInterval = minimumTracked) -> [Int: Double] {
        var total = Array(repeating: 0.0, count: 24)
        var slouch = Array(repeating: 0.0, count: 24)
        for day in days {
            guard let hourlyTotal = day.hourlyTotal, let hourlySlouch = day.hourlySlouch,
                hourlyTotal.count == 24, hourlySlouch.count == 24
            else { continue }
            for hour in 0..<24 {
                total[hour] += hourlyTotal[hour]
                slouch[hour] += hourlySlouch[hour]
            }
        }
        var result: [Int: Double] = [:]
        for hour in 0..<24 where total[hour] >= minimumTracked {
            result[hour] = min(1, slouch[hour] / total[hour])
        }
        return result
    }

    /// The hour with the highest slouch share, if any hour slouched at all.
    static func worstHour(for days: [DailyStats]) -> Int? {
        guard let worst = ratios(for: days).max(by: { $0.value < $1.value }), worst.value > 0 else { return nil }
        return worst.key
    }

    /// One day's share for one hour, for the heatmap; nil when barely tracked.
    static func ratio(of day: DailyStats, hour: Int, minimumTracked: TimeInterval = 60) -> Double? {
        guard let total = day.hourlyTotal?[safe: hour], let slouch = day.hourlySlouch?[safe: hour],
            total >= minimumTracked
        else { return nil }
        return min(1, slouch / total)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
