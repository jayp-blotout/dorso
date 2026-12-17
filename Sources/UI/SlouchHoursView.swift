import SwiftUI

/// A week by hour heatmap of slouching, with the takeaway in one line.
struct SlouchHoursCard: View {
    let days: [DailyStats]

    private static let cellSpacing: CGFloat = 2
    private static let labelWidth: CGFloat = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.brandCyan)
                Text(L("analytics.slouchHours"))
                    .font(.system(size: 12, weight: .semibold))
            }

            Text(takeaway)
                .font(.system(size: 12))
                .foregroundColor(.secondary)

            VStack(spacing: Self.cellSpacing) {
                ForEach(days) { day in
                    HStack(spacing: Self.cellSpacing) {
                        Text(day.date, format: .dateTime.weekday(.abbreviated))
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                            .frame(width: Self.labelWidth, alignment: .leading)
                        ForEach(0..<24, id: \.self) { hour in
                            cell(SlouchHours.ratio(of: day, hour: hour))
                        }
                    }
                }
                hourAxis
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(takeaway)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(NSColor.controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func cell(_ ratio: Double?) -> some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(ratio.map { Color.orange.opacity(0.12 + 0.88 * $0) } ?? Color.primary.opacity(0.05))
            .frame(maxWidth: .infinity)
            .frame(height: 12)
    }

    /// Hour labels every six hours, in the user's 12/24-hour style.
    private var hourAxis: some View {
        HStack(spacing: Self.cellSpacing) {
            Color.clear.frame(width: Self.labelWidth, height: 1)
            ForEach(0..<24, id: \.self) { hour in
                Text(hour % 6 == 0 ? Self.hourLabel(hour) : "")
                    .font(.system(size: 8))
                    .foregroundColor(.secondary)
                    .fixedSize()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var takeaway: String {
        guard let hour = SlouchHours.worstHour(for: days) else { return L("analytics.slouchHours.empty") }
        return L("analytics.slouchHours.worst", Self.timeLabel(hour))
    }

    /// A full time ("15:00", "3 PM"): a bare hour reads oddly on 24-hour clocks.
    static func timeLabel(_ hour: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate("j")
        if !formatter.dateFormat.contains("a") { formatter.dateFormat = "HH:mm" }
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return formatter.string(from: date)
    }

    static func hourLabel(_ hour: Int) -> String {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("j")
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return formatter.string(from: date)
    }
}
