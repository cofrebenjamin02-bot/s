import SwiftUI
import AVFoundation

final class PreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let c = previewLayer.connection, c.isVideoOrientationSupported {
            switch window?.windowScene?.interfaceOrientation {
            case .landscapeLeft: c.videoOrientation = .landscapeLeft
            case .landscapeRight: c.videoOrientation = .landscapeRight
            case .portraitUpsideDown: c.videoOrientation = .portraitUpsideDown
            default: c.videoOrientation = .portrait
            }
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspect
        return v
    }
    func updateUIView(_ uiView: PreviewUIView, context: Context) {}
}

struct ContentView: View {
    @StateObject private var controller = StreamController()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: controller.session).ignoresSafeArea()

            VStack {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(controller.status).bold()
                        Text("Clave: \(controller.key)")
                        if controller.addresses.isEmpty {
                            Text("Sin red (activa Wi-Fi o Punto de acceso)")
                        } else {
                            ForEach(controller.addresses, id: \.self) { ip in
                                Text("\(ip):\(String(StreamController.port))")
                            }
                        }
                    }
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(8)
                    .background(Color.black.opacity(0.6))
                    .cornerRadius(8)
                    Spacer()
                }
                Spacer()
                HStack {
                    Button("Actualizar IP") { controller.refreshAddresses() }
                    Spacer()
                    Button("Cambiar camara") { controller.switchCamera() }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
        .onAppear { controller.start() }
    }
}
