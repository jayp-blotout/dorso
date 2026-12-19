import SwiftUI

/// The Live view window: camera feed with the pose overlay, and the sidebar.
struct LiveView: View {
    @ObservedObject var model: LiveViewModel

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                feed
                    .aspectRatio(4.0 / 3.0, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                caption
            }
            .padding(20)
            .frame(minWidth: 480)

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 1)

            LiveViewSidebar(model: model)
                .frame(width: 290)
        }
        .frame(minWidth: 800, minHeight: 520)
        .background(Color(NSColor.windowBackgroundColor))
    }

    private var feed: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.9))
            if model.availability.isLive || model.availability == .startingCamera {
                LiveCameraPreview(session: model.session)
                LivePoseOverlay(pose: model.pose, baseline: model.snapshot.baseline, status: model.status)
            }
            if model.availability.isLive {
                LiveStatusPill(status: model.status)
                    .padding(.top, 12)
            } else {
                emptyState
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            if model.availability == .startingCamera || model.availability == .calibrating {
                ProgressView()
                    .controlSize(.small)
            }
            Text(LiveViewCopy.empty(model.availability) ?? "")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.85))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            if let action = LiveViewCopy.emptyAction(model.availability) {
                LiveBrandButton(title: action) { model.performEmptyAction() }
                    .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var caption: some View {
        HStack {
            if model.hasSkeleton {
                Text(L("live.caption"))
            }
            Spacer()
            if let name = model.cameraName {
                Text(name)
            }
        }
        .font(.system(size: 11))
        .foregroundColor(.secondary)
        .lineLimit(1)
    }
}

/// The one status pill over the feed.
struct LiveStatusPill: View {
    let status: LiveStatus

    private var dot: Color {
        switch status {
        case .good: return .green
        case .drifting: return .orange
        case .bad: return .red
        case .noPerson: return .gray
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(dot)
                .frame(width: 7, height: 7)
            Text(LiveViewCopy.status(status))
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.black.opacity(0.6)))
        .animation(.easeInOut(duration: 0.2), value: status)
    }
}

/// Brand button: cyan text on a 10% cyan fill with a 30% cyan border.
struct LiveBrandButton: View {
    let title: String
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(isEnabled ? .brandCyan : .secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isEnabled ? Color.brandCyan.opacity(0.1) : Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isEnabled ? Color.brandCyan.opacity(0.3) : Color.primary.opacity(0.08), lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}
