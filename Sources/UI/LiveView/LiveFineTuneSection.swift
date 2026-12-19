import SwiftUI

/// Flag as bad / This is fine, the result line, the samples, and Reset.
struct LiveFineTuneSection: View {
    @ObservedObject var model: LiveViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LiveSectionHeader(title: L("live.fineTune"), subtitle: L("live.fineTune.sub"))
            if model.needsSkeleton {
                Text(L("live.noSkeleton"))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                LiveBrandButton(title: L("live.recalibrate.button")) { model.recalibrate() }
                    .fixedSize()
            } else {
                buttons
                status
                samples
                reset
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            LiveBrandButton(title: L("live.flagBad"), isEnabled: model.canCapture) { model.capture(.shouldWarn) }
            LiveBrandButton(title: L("live.thisIsFine"), isEnabled: model.canCapture) { model.capture(.isFine) }
        }
    }

    @ViewBuilder private var status: some View {
        if let progress = model.captureProgress {
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: progress)
                    .tint(.brandCyan)
                Text(L("live.capturing"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
        } else if let text = model.resultText {
            VStack(alignment: .leading, spacing: 8) {
                Text(text)
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                if let hint = model.savedHint {
                    Text(hint)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if model.suggestsRecalibration {
                    LiveBrandButton(title: L("live.recalibrate.button")) { model.recalibrate() }
                        .fixedSize()
                }
            }
        } else {
            Text(L("live.captureHint"))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        }
    }

    private var samples: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("live.samples"))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .padding(.bottom, 4)
            if model.snapshot.samples.isEmpty {
                Text(L("live.samples.empty"))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            ForEach(Array(model.snapshot.samples.reversed().enumerated()), id: \.element.id) { index, sample in
                if index > 0 { SubtleDivider() }
                LiveSampleRow(sample: sample) { model.removeSample(sample.id) }
            }
        }
    }

    private var reset: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("live.reset.warning"))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(L("live.reset")) { model.resetTuning() }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(model.snapshot.samples.isEmpty ? .secondary : .brandCyan)
                .disabled(model.snapshot.samples.isEmpty)
        }
        .padding(.top, 4)
    }
}

/// One stored sample, removable.
struct LiveSampleRow: View {
    let sample: TuningSample
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(sample.kind == .shouldWarn ? Color.red : Color.secondary)
                .frame(width: 6, height: 6)
            Text(LiveViewCopy.sample(sample))
                .font(.system(size: 12))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(sample.recordedAt.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 11).monospacedDigit())
                .foregroundColor(.secondary)
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary.opacity(0.7))
            }
            .buttonStyle(.plain)
            .help(L("live.sample.remove"))
            .accessibilityLabel(L("live.sample.remove"))
        }
        .padding(.vertical, 6)
    }
}
