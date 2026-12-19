import CoreGraphics
import Foundation

/// Where the pose overlay goes on the preview. Vision points are normalized
/// with the origin bottom-left; the view's origin is top-left and the preview
/// is mirrored like a mirror, so the overlay is too.
struct LiveOverlayGeometry: Equatable {
    var nose: CGPoint?
    var leftEye: CGPoint?
    var rightEye: CGPoint?
    var leftShoulder: CGPoint?
    var rightShoulder: CGPoint?
    /// Midpoint of the shoulder line, where the neck line starts.
    var neck: CGPoint?
    /// Calibrated nose position on today's shoulders: the dashed outline.
    var calibratedNose: CGPoint?

    /// The video's rect inside a view of `size`, letterboxed like `.resizeAspect`.
    static func videoRect(in size: CGSize, aspectRatio: Double) -> CGRect {
        guard size.width > 0, size.height > 0, aspectRatio > 0 else { return .zero }
        let viewAspect = Double(size.width / size.height)
        if viewAspect > aspectRatio {
            let width = size.height * CGFloat(aspectRatio)
            return CGRect(x: (size.width - width) / 2, y: 0, width: width, height: size.height)
        }
        let height = size.width / CGFloat(aspectRatio)
        return CGRect(x: 0, y: (size.height - height) / 2, width: size.width, height: height)
    }

    /// A normalized Vision point in view coordinates inside `rect`.
    static func viewPoint(_ point: CGPoint, in rect: CGRect, mirrored: Bool) -> CGPoint {
        let x = mirrored ? 1 - point.x : point.x
        return CGPoint(x: rect.minX + x * rect.width, y: rect.minY + (1 - point.y) * rect.height)
    }

    /// Where the nose sat at calibration, measured up from the current shoulders
    /// by the calibrated head height (in shoulder widths). Normalized Vision space.
    static func calibratedNose(
        leftShoulder: CGPoint, rightShoulder: CGPoint, headHeight: Double, aspectRatio: Double
    ) -> CGPoint? {
        let aspect = CGFloat(aspectRatio)
        let (left, right) =
            leftShoulder.x <= rightShoulder.x
            ? (leftShoulder, rightShoulder) : (rightShoulder, leftShoulder)
        let dx = (right.x - left.x) * aspect
        let dy = right.y - left.y
        let span = hypot(dx, dy)
        guard span > CGFloat(PoseMetrics.minimumSpan) else { return nil }
        let height = CGFloat(headHeight) * span
        let midX = (left.x + right.x) / 2 * aspect
        let midY = (left.y + right.y) / 2
        // Perpendicular to the shoulder line, pointing up the image.
        let upX = -dy / span
        let upY = dx / span
        return CGPoint(x: (midX + upX * height) / aspect, y: midY + upY * height)
    }

    static func make(
        frame: PoseFrame, baseline: SkeletonBaseline?, size: CGSize, mirrored: Bool = true
    ) -> LiveOverlayGeometry {
        let rect = videoRect(in: size, aspectRatio: frame.aspectRatio)
        func map(_ point: CGPoint?) -> CGPoint? { point.map { viewPoint($0, in: rect, mirrored: mirrored) } }
        var geometry = LiveOverlayGeometry(
            nose: map(frame.nose), leftEye: map(frame.leftEye), rightEye: map(frame.rightEye),
            leftShoulder: map(frame.leftShoulder), rightShoulder: map(frame.rightShoulder))
        guard let left = frame.leftShoulder, let right = frame.rightShoulder else { return geometry }
        geometry.neck = map(CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2))
        if let neutral = baseline?.headHeight?.neutral {
            geometry.calibratedNose = map(
                calibratedNose(
                    leftShoulder: left, rightShoulder: right, headHeight: neutral, aspectRatio: frame.aspectRatio))
        }
        return geometry
    }
}
