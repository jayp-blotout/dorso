import AVFoundation
import AppKit
import SwiftUI

/// The detector's own capture session, shown mirrored and letterboxed (`.resizeAspect`)
/// so `LiveOverlayGeometry` lines up with it.
struct LiveCameraPreview: NSViewRepresentable {
    let session: AVCaptureSession?

    func makeNSView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.attach(session)
        return view
    }

    func updateNSView(_ view: PreviewView, context: Context) {
        view.attach(session)
    }

    static func dismantleNSView(_ view: PreviewView, coordinator: ()) {
        view.attach(nil)
    }

    final class PreviewView: NSView {
        private let previewLayer = AVCaptureVideoPreviewLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            previewLayer.videoGravity = .resizeAspect
            layer?.addSublayer(previewLayer)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            nil
        }

        func attach(_ session: AVCaptureSession?) {
            guard previewLayer.session !== session else { return }
            previewLayer.session = session
            guard let connection = previewLayer.connection, connection.isVideoMirroringSupported else { return }
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            previewLayer.frame = bounds
            CATransaction.commit()
        }
    }
}
