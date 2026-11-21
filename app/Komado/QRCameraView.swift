// SPDX-License-Identifier: Apache-2.0
import AVFoundation
import KomadoCore
import SwiftUI

/// The camera preview that reports the first QR code it reads (spec 7.3).
struct QRCameraView: NSViewRepresentable {
    let onRead: @MainActor (String) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        context.coordinator.start(in: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onRead: onRead) }

    final class Coordinator: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
        private let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "dev.komado.app.qr-camera")
        private let onRead: @MainActor (String) -> Void
        private var done = false
        private var lastRead = Date.distantPast

        init(onRead: @escaping @MainActor (String) -> Void) {
            self.onRead = onRead
        }

        @MainActor func start(in view: NSView) {
            guard let camera = AVCaptureDevice.default(for: .video),
                let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input)
            else { return }
            session.addInput(input)
            let output = AVCaptureVideoDataOutput()
            output.setSampleBufferDelegate(self, queue: queue)
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.videoGravity = .resizeAspectFill
            preview.frame = view.bounds
            preview.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            view.layer?.addSublayer(preview)
            queue.async { self.session.startRunning() }
        }

        func stop() {
            queue.async { self.session.stopRunning() }
        }

        func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
            // A few reads a second find a code held up to the camera; every frame would only add load.
            guard !done, Date().timeIntervalSince(lastRead) > 0.2, let frame = sampleBuffer.imageBuffer else { return }
            lastRead = Date()
            guard let text = (try? QRCode.read(from: frame))?.first else { return }
            done = true
            Task { @MainActor in onRead(text) }
        }
    }
}
