import SwiftUI

/// Metrics, Fine-tune, samples, and the warning pause.
struct LiveViewSidebar: View {
    @ObservedObject var model: LiveViewModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    metrics
                    SubtleDivider()
                    LiveFineTuneSection(model: model)
                }
                .padding(20)
            }
            SubtleDivider()
            footer
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
    }

    private var metrics: some View {
        VStack(alignment: .leading, spacing: 0) {
            LiveSectionHeader(title: L("live.metrics"), subtitle: L("live.metrics.sub"))
                .padding(.bottom, 6)
            ForEach(Array(LiveMetric.allCases.enumerated()), id: \.element) { index, row in
                if index > 0 { SubtleDivider() }
                LiveMetricRow(name: LiveViewCopy.name(row), display: model.display(row))
            }
        }
    }

    private var footer: some View {
        HStack {
            Toggle(L("live.pauseWarnings"), isOn: $model.pausesWarnings)
                .toggleStyle(.checkbox)
                .tint(.brandCyan)
                .font(.system(size: 12))
            Spacer()
        }
    }
}

struct LiveSectionHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Name, value / limit, and a slim bar whose tick marks the limit.
struct LiveMetricRow: View {
    let name: String
    let display: LiveMetricDisplay

    private var barColor: Color {
        switch display.tone {
        case .normal: return Color.secondary.opacity(0.7)
        case .amber: return .orange
        case .red: return .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(name)
                    .font(.system(size: 13))
                if display.isTuned {
                    Text(L("live.tuned"))
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 4)
                Text(display.value)
                    .font(.system(size: 13).monospacedDigit())
                if let limit = display.limit {
                    Text("/ " + limit)
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundColor(.secondary)
                }
            }
            if let fill = display.fill {
                bar(fill: fill)
            }
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    private func bar(fill: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.1))
                Capsule()
                    .fill(barColor)
                    .frame(width: proxy.size.width * fill)
                    .animation(.easeOut(duration: 0.2), value: fill)
                Rectangle()
                    .fill(Color.primary.opacity(0.55))
                    .frame(width: 1.5, height: 9)
                    .offset(x: proxy.size.width * LiveMetricFormatter.tickPosition - 0.75)
            }
        }
        .frame(height: 3)
    }
}
