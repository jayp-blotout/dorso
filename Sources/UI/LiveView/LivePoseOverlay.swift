import SwiftUI

/// Thin pose overlay: shoulder line, neck, eyes and nose, tinted by the status,
/// plus a dashed line up to where the nose sat at calibration.
struct LivePoseOverlay: View {
    let pose: PoseFrame?
    let baseline: SkeletonBaseline?
    let status: LiveStatus

    private var tint: Color {
        switch status {
        case .bad: return .red
        case .drifting: return .orange
        case .good, .noPerson: return .white
        }
    }

    var body: some View {
        Canvas { context, size in
            guard let pose else { return }
            let geometry = LiveOverlayGeometry.make(frame: pose, baseline: baseline, size: size)
            drawOutline(geometry, in: &context)
            drawSkeleton(geometry, in: &context)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawOutline(_ geometry: LiveOverlayGeometry, in context: inout GraphicsContext) {
        guard let neck = geometry.neck, let target = geometry.calibratedNose else { return }
        var path = Path()
        path.move(to: neck)
        path.addLine(to: target)
        let ghost = Color.white.opacity(0.45)
        context.stroke(path, with: .color(ghost), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        context.fill(dot(target, radius: 2.5), with: .color(ghost))
    }

    private func drawSkeleton(_ geometry: LiveOverlayGeometry, in context: inout GraphicsContext) {
        var lines = Path()
        if let left = geometry.leftShoulder, let right = geometry.rightShoulder {
            lines.move(to: left)
            lines.addLine(to: right)
        }
        if let neck = geometry.neck, let nose = geometry.nose {
            lines.move(to: neck)
            lines.addLine(to: nose)
        }
        context.stroke(lines, with: .color(tint.opacity(0.9)), lineWidth: 1.5)
        for point in [geometry.leftShoulder, geometry.rightShoulder, geometry.nose].compactMap({ $0 }) {
            context.fill(dot(point, radius: 3.5), with: .color(tint))
        }
        for point in [geometry.leftEye, geometry.rightEye, geometry.neck].compactMap({ $0 }) {
            context.fill(dot(point, radius: 2.5), with: .color(tint))
        }
    }

    private func dot(_ center: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }
}
