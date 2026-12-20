import AVFoundation
import SwiftUI
import UIKit

/// Camera preview that reports the first Helm QR code it sees.
struct QRScannerView: UIViewRepresentable {
    let onCode: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCode: onCode)
    }

    func makeUIView(context: Context) -> ScannerView {
        let view = ScannerView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: ScannerView, context: Context) {
        context.coordinator.onCode = onCode
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        var onCode: (String) -> Void
        private var delivered = false

        init(onCode: @escaping (String) -> Void) {
            self.onCode = onCode
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !delivered,
                  let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  object.type == .qr,
                  let value = object.stringValue else {
                return
            }
            delivered = true
            DispatchQueue.main.async { [weak self] in
                self?.onCode(value)
            }
        }
    }
}

final class ScannerView: UIView {
    weak var coordinator: QRScannerView.Coordinator?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "studio.helm.scanner")
    private var configured = false
    private var running = false

    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    private var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            configureIfNeeded()
            start()
        } else {
            stop()
        }
    }

    private func configureIfNeeded() {
        guard !configured else { return }
        configured = true
        previewLayer.session = session
        previewLayer.videoGravity = .resizeAspectFill
        let delegate = coordinator
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            if let device = AVCaptureDevice.default(for: .video),
               let input = try? AVCaptureDeviceInput(device: device),
               self.session.canAddInput(input) {
                self.session.addInput(input)
            }
            let output = AVCaptureMetadataOutput()
            if self.session.canAddOutput(output) {
                self.session.addOutput(output)
                output.setMetadataObjectsDelegate(delegate, queue: .main)
                if output.availableMetadataObjectTypes.contains(.qr) {
                    output.metadataObjectTypes = [.qr]
                }
            }
            self.session.commitConfiguration()
        }
    }

    private func start() {
        guard !running else { return }
        running = true
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    private func stop() {
        guard running else { return }
        running = false
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }
}
