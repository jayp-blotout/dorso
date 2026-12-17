import AppKit
import SwiftUI

// MARK: - Model

@MainActor
final class GuidedResetModel: ObservableObject {
    enum Step: Equatable {
        case chinTucks, shouldersBack, sitTall, done
    }

    static let reps = 5

    @Published var step: Step = .chinTucks
    /// One entry per finished chin tuck: true when the camera saw it.
    @Published var reps: [Bool] = []
    /// 0...1 through the current timed part.
    @Published var progress: Double = 0
    /// Whether the camera is watching (it can count chin tucks).
    @Published var canCount = false
}

// MARK: - View

struct GuidedResetView: View {
    @ObservedObject var model: GuidedResetModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text(L("reset.title"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary)

            Image(systemName: symbol)
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(Color.brandCyan)
                .frame(height: 56)
                .id(model.step)
                .transition(.scale(scale: 0.8).combined(with: .opacity))

            VStack(spacing: 6) {
                Text(instruction)
                    .font(.system(size: 18, weight: .semibold))
                    .multilineTextAlignment(.center)
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Always laid out, so the window keeps its height between steps.
            HStack(spacing: 10) {
                ForEach(0..<GuidedResetModel.reps, id: \.self) { index in
                    repDot(index)
                }
            }
            .opacity(model.step == .chinTucks ? 1 : 0)
            .accessibilityHidden(model.step != .chinTucks)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("reset.repsDone", model.reps.count, GuidedResetModel.reps))

            ProgressView(value: model.progress)
                .progressViewStyle(.linear)
                .tint(.brandCyan)

            Button(model.step == .done ? L("common.done") : L("reset.skip"), action: onClose)
                .keyboardShortcut(model.step == .done ? .defaultAction : .cancelAction)
        }
        .padding(28)
        .frame(width: 380)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.step)
        .animation(.easeOut(duration: 0.2), value: model.reps)
    }

    private func repDot(_ index: Int) -> some View {
        let done = index < model.reps.count
        let seen = done && model.reps[index]
        return ZStack {
            Circle()
                .fill(done ? Color.brandCyan : Color.primary.opacity(0.08))
                .frame(width: 22, height: 22)
            if seen {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.onBrandCyan)
            }
        }
    }

    private var symbol: String {
        switch model.step {
        case .chinTucks: return "arrow.uturn.backward.circle"
        case .shouldersBack: return "arrow.left.and.right.circle"
        case .sitTall: return "arrow.up.circle"
        case .done: return "checkmark.circle.fill"
        }
    }

    private var instruction: String {
        switch model.step {
        case .chinTucks: return L("reset.chinTucks")
        case .shouldersBack: return L("reset.shouldersBack")
        case .sitTall: return L("reset.sitTall")
        case .done: return L("reset.done")
        }
    }

    private var detail: String {
        switch model.step {
        case .chinTucks: return L(model.canCount ? "reset.chinTucks.detail.counting" : "reset.chinTucks.detail")
        case .shouldersBack: return L("reset.shouldersBack.detail")
        case .sitTall: return L("reset.sitTall.detail")
        case .done: return L("reset.done.detail")
        }
    }
}

// MARK: - Controller

/// A 30-second guided reset: chin tucks (counted by the camera when it can see
/// them), shoulder blades back, then sitting tall. Every step also moves on by
/// itself, so it never waits on detection.
@MainActor
final class GuidedResetController: NSWindowController, NSWindowDelegate {
    static let repWindow: TimeInterval = 4
    static let shouldersHold: TimeInterval = 8
    static let sitTallHold: TimeInterval = 5

    let model = GuidedResetModel()
    weak var appDelegate: AppDelegate?
    var onFinish: (() -> Void)?

    private var counter = ChinTuckCounter()
    private var ticker: Timer?
    private var stepStart: TimeInterval = 0
    private weak var detector: PostureDetector?
    private var previousCalibrationCallback: ((CalibrationSample) -> Void)?
    private var isFinished = false

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 340),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        self.init(window: window)
        let view = GuidedResetView(model: self.model) { [weak self] in self?.close() }
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = [.preferredContentSize]
        window.contentViewController = hosting
        window.title = L("reset.title")
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.centerOnActiveScreen()
        window.delegate = self
    }

    /// Watches `detector` for chin tucks when it is the camera.
    func start(detector: PostureDetector?) {
        if let detector, detector.trackingSource == .camera {
            self.detector = detector
            model.canCount = true
            previousCalibrationCallback = detector.onCalibrationUpdate
            detector.onCalibrationUpdate = { [weak self] sample in
                MainActor.assumeIsolated { self?.frameReceived(sample) }
            }
        }
        begin(.chinTucks)
        let ticker = Timer(timeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker
        showWindow(nil)
    }

    private func begin(_ step: GuidedResetModel.Step) {
        model.step = step
        model.progress = 0
        stepStart = ProcessInfo.processInfo.systemUptime
    }

    private func frameReceived(_ sample: CalibrationSample) {
        guard model.step == .chinTucks, case .camera(let camera) = sample else { return }
        if counter.ingest(camera.metrics?.headForward) {
            completeRep(seen: true)
        }
    }

    private func completeRep(seen: Bool) {
        model.reps.append(seen)
        stepStart = ProcessInfo.processInfo.systemUptime
        if model.reps.count >= GuidedResetModel.reps {
            begin(.shouldersBack)
        }
    }

    private func tick() {
        let elapsed = ProcessInfo.processInfo.systemUptime - stepStart
        switch model.step {
        case .chinTucks:
            let done = Double(model.reps.count) + min(1, elapsed / Self.repWindow)
            model.progress = done / Double(GuidedResetModel.reps)
            if elapsed >= Self.repWindow { completeRep(seen: false) }
        case .shouldersBack:
            model.progress = min(1, elapsed / Self.shouldersHold)
            if elapsed >= Self.shouldersHold { begin(.sitTall) }
        case .sitTall:
            model.progress = min(1, elapsed / Self.sitTallHold)
            if elapsed >= Self.sitTallHold {
                begin(.done)
                model.progress = 1
                stopWatching()
            }
        case .done:
            break
        }
    }

    private func stopWatching() {
        ticker?.invalidate()
        ticker = nil
        if let detector {
            detector.onCalibrationUpdate = previousCalibrationCallback
            self.detector = nil
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard !isFinished else { return }
        isFinished = true
        stopWatching()
        if let window = notification.object as? NSWindow {
            appDelegate?.restoreAccessoryActivationPolicyIfNeeded(excluding: window)
        }
        onFinish?()
    }
}
