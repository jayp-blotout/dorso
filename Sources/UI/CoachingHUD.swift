import AppKit
import SwiftUI

/// What the coaching card says.
enum CoachingMessage: Hashable {
    case issue(PostureIssue)
    /// Shown briefly after correcting a warned-about issue.
    case recovered
    /// Shown while nobody is at the desk.
    case away
    /// Sat this many minutes without a break.
    case standUp(minutes: Int)
    /// Lots of warnings lately: points to the guided reset.
    case resetSuggestion

    /// Confirmations and reminders time out on their own; warnings stay while they apply.
    var autoHideDelay: TimeInterval? {
        switch self {
        case .recovered: return CoachingHUD.recoveredDisplayTime
        case .standUp: return CoachingHUD.standUpDisplayTime
        case .resetSuggestion: return CoachingHUD.suggestionDisplayTime
        case .issue, .away: return nil
        }
    }

    var title: String {
        switch self {
        case .issue(let issue): return L("coaching.\(issue.rawValue).title")
        case .recovered: return L("coaching.recovered.title")
        case .away: return L("coaching.away.title")
        case .standUp: return L("coaching.standUp.title")
        case .resetSuggestion: return L("coaching.resetSuggestion.title")
        }
    }

    var hint: String {
        switch self {
        case .issue(let issue): return L("coaching.\(issue.rawValue).hint")
        case .recovered: return L("coaching.recovered.hint")
        case .away: return L("coaching.away.hint")
        case .standUp(let minutes): return L("coaching.standUp.hint", minutes)
        case .resetSuggestion: return L("coaching.resetSuggestion.hint")
        }
    }

    var symbol: String {
        switch self {
        case .issue(.headDropped), .issue(.headTiltedDown): return "arrow.up.circle.fill"
        case .issue(.leaningIn): return "arrow.uturn.backward.circle.fill"
        case .issue(.shouldersUneven): return "equal.circle.fill"
        case .issue(.lookingDown): return "display"
        case .issue(.setupChanged): return "camera.viewfinder"
        case .recovered: return "checkmark.circle.fill"
        case .away: return "pause.circle.fill"
        case .standUp: return "figure.walk"
        case .resetSuggestion: return "arrow.counterclockwise.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .issue(.setupChanged): return .secondary
        case .issue: return .orange
        case .recovered: return .brandCyan
        case .away: return .secondary
        case .standUp, .resetSuggestion: return .brandCyan
        }
    }
}

@MainActor
final class CoachingModel: ObservableObject {
    @Published var message: CoachingMessage?
}

struct CoachingCard: View {
    @ObservedObject var model: CoachingModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let message = model.message {
                card(for: message)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
                    .id(message)
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: model.message)
        .frame(width: CoachingHUD.size.width, height: CoachingHUD.size.height)
    }

    private func card(for message: CoachingMessage) -> some View {
        HStack(spacing: 14) {
            Image(systemName: message.symbol)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(message.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(message.title)
                    .font(.system(size: 17, weight: .semibold))
                Text(message.hint)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: CoachingHUD.size.width - 24)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.95))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(message.tint.opacity(0.35), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
        .accessibilityElement(children: .combine)
    }
}

/// A floating card that says what is wrong with posture and how to fix it.
/// Sits above the blur, so it stays sharp: a clear place for the eyes to land.
@MainActor
final class CoachingHUD {
    static let size = CGSize(width: 440, height: 130)
    /// How long the "that's it" confirmation stays up.
    static let recoveredDisplayTime: TimeInterval = 1.4
    /// How long a stand-up reminder stays up.
    static let standUpDisplayTime: TimeInterval = 20
    /// How long the guided-reset suggestion stays up.
    static let suggestionDisplayTime: TimeInterval = 10

    private var panel: NSPanel?
    private let model = CoachingModel()
    private var hideTimer: Timer?

    var message: CoachingMessage? { model.message }
    var hasWindow: Bool { panel != nil }

    /// Builds the window. Call inside AppDelegate.withAccessoryActivationPolicy,
    /// like the overlay windows, so it can float above fullscreen apps.
    func prepareWindow() {
        guard panel == nil else { return }
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .aboveFullscreen
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: CoachingCard(model: model))
        self.panel = panel
    }

    /// Showing what is already up does nothing, so the confirmation's timer keeps running.
    func show(_ message: CoachingMessage) {
        guard message != model.message else { return }
        hideTimer?.invalidate()
        hideTimer = nil
        if let delay = message.autoHideDelay {
            hideTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.hide() }
            }
        }
        if let panel {
            positionOnActiveScreen(panel)
            // Re-order each time: rebuilt blur windows would otherwise cover it.
            panel.orderFrontRegardless()
        }
        model.message = message
    }

    func hide() {
        hideTimer?.invalidate()
        hideTimer = nil
        model.message = nil
    }

    private func positionOnActiveScreen(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        panel.setFrameOrigin(
            NSPoint(x: visible.midX - Self.size.width / 2, y: visible.maxY - Self.size.height - 24))
    }
}
