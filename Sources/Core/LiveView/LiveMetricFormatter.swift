import Foundation

/// One metrics row as the sidebar shows it: value, limit, bar and "Tuned".
struct LiveMetricDisplay: Equatable {
    enum Tone: Equatable {
        case normal
        /// Getting close to the limit.
        case amber
        /// At or past the limit.
        case red
    }

    var value: String
    /// Nil for headRoll (display-only) and when there is no calibrated limit.
    var limit: String?
    /// Bar fill 0...1; nil hides the bar.
    var fill: Double?
    var tone: Tone
    var isTuned: Bool
}

/// Turns ratios into percentage points of the metric's normalizing span away from
/// the calibrated neutral, and radians into degrees. The limit sits at `tickPosition` of the bar.
enum LiveMetricFormatter {
    static let tickPosition = 0.7
    static let amberRatio = 0.6
    static let placeholder = "—"

    static func display(
        _ row: LiveMetric, metrics: PoseMetrics?, snapshot: TuningSnapshot, locale: Locale = .current
    ) -> LiveMetricDisplay {
        guard let poseMetric = row.poseMetric else {
            let value = metrics?.headRoll.map { degrees(abs($0), locale: locale) } ?? placeholder
            return LiveMetricDisplay(value: value, limit: nil, fill: nil, tone: .normal, isTuned: false)
        }
        guard let band = snapshot.baseline?.band(poseMetric), let limit = snapshot.limits[poseMetric] else {
            return LiveMetricDisplay(value: placeholder, limit: nil, fill: nil, tone: .normal, isTuned: false)
        }
        let isTuned = row.isTunable && limit.isTuned
        let limitText = format(limit.enter, metric: poseMetric, signed: false, locale: locale)
        guard let current = metrics?.value(poseMetric) else {
            return LiveMetricDisplay(value: placeholder, limit: limitText, fill: 0, tone: .normal, isTuned: isTuned)
        }
        let delta = current - band.neutral
        let bad = poseMetric.badDirection == 0 ? abs(delta) : delta * poseMetric.badDirection
        let ratio = limit.enter > 0 ? max(0, bad) / limit.enter : 0
        return LiveMetricDisplay(
            value: format(delta, metric: poseMetric, signed: true, locale: locale),
            limit: limitText,
            fill: min(1, ratio * tickPosition),
            tone: tone(ratio: ratio),
            isTuned: isTuned)
    }

    static func tone(ratio: Double) -> LiveMetricDisplay.Tone {
        if ratio >= 1 { return .red }
        if ratio >= amberRatio { return .amber }
        return .normal
    }

    /// A limit or deviation: degrees for shoulder tilt, else percentage points of the normalizing span.
    static func format(_ amount: Double, metric: PoseMetric, signed: Bool, locale: Locale = .current) -> String {
        if metric == .shoulderTilt {
            return degrees(abs(amount), digits: signed ? 1 : 0, locale: locale)
        }
        let percent = amount * 100
        let digits = signed ? 1 : 0
        let style = FloatingPointFormatStyle<Double>(locale: locale).precision(.fractionLength(digits))
        let number = signed ? percent.formatted(style.sign(strategy: .always())) : percent.formatted(style)
        return number + "%"
    }

    static func degrees(_ radians: Double, digits: Int = 1, locale: Locale = .current) -> String {
        let style = FloatingPointFormatStyle<Double>(locale: locale).precision(.fractionLength(digits))
        return (radians * 180 / .pi).formatted(style) + "°"
    }
}
