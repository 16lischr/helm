import AVFoundation
import SwiftUI
import UIKit

final class VideoLayerUIView: UIView {
    override class var layerClass: AnyClass {
        AVSampleBufferDisplayLayer.self
    }

    var displayLayer: AVSampleBufferDisplayLayer {
        layer as! AVSampleBufferDisplayLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// Hardware-accelerated video surface backed by `AVSampleBufferDisplayLayer`.
struct VideoLayerView: UIViewRepresentable {
    let sink: VideoSink

    func makeUIView(context: Context) -> VideoLayerUIView {
        let view = VideoLayerUIView()
        view.displayLayer.videoGravity = .resizeAspect
        sink.attach(view.displayLayer)
        return view
    }

    func updateUIView(_ uiView: VideoLayerUIView, context: Context) {
        sink.attach(uiView.displayLayer)
    }
}
