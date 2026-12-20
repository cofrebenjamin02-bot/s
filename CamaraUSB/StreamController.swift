import AVFoundation
import CoreImage
import UIKit

final class StreamController: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    static let port: UInt16 = 8080

    @Published var status = "Iniciando..."
    @Published var addresses: [String] = []
    let key: String
    let session = AVCaptureSession()

    private let output = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "camera.session")
    private let frameQueue = DispatchQueue(label: "camera.frames")
    private let ciContext = CIContext()
    private let server: MjpegServer
    private var useFront = false
    private var lastOrientation: UIDeviceOrientation = .landscapeLeft
    private var clients = 0
    private var started = false

    override init() {
        key = String(format: "%04d", Int.random(in: 0...9999))
        server = MjpegServer(port: StreamController.port, key: key)
        super.init()
        server.onClientsChanged = { [weak self] n in
            self?.clients = n
            self?.refreshStatus()
        }
        UIApplication.shared.isIdleTimerDisabled = true
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        NotificationCenter.default.addObserver(forName: UIDevice.orientationDidChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            let o = UIDevice.current.orientation
            if o.isPortrait || o.isLandscape { self?.lastOrientation = o }
        }
        let o = UIDevice.current.orientation
        if o.isPortrait || o.isLandscape { lastOrientation = o }
    }

    func start() {
        guard !started else { return }
        started = true
        AVCaptureDevice.requestAccess(for: .video) { granted in
            guard granted else {
                DispatchQueue.main.async { self.status = "Falta permiso de camara (Ajustes > Camara USB)" }
                return
            }
            self.sessionQueue.async {
                self.configureSession()
                self.session.startRunning()
            }
            do {
                try self.server.start()
            } catch {
                DispatchQueue.main.async { self.status = "No se pudo abrir el puerto: \(error.localizedDescription)" }
                return
            }
            DispatchQueue.main.async {
                self.addresses = StreamController.localIPv4Addresses()
                self.refreshStatus()
            }
        }
    }

    func switchCamera() {
        useFront.toggle()
        sessionQueue.async { self.configureSession() }
    }

    func refreshAddresses() {
        addresses = StreamController.localIPv4Addresses()
    }

    private func refreshStatus() {
        DispatchQueue.main.async {
            self.status = self.clients > 0 ? "Transmitiendo al PC" : "Esperando al PC..."
        }
    }

    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .hd1280x720
        session.inputs.forEach { session.removeInput($0) }
        let position: AVCaptureDevice.Position = useFront ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }
        session.addInput(input)
        if session.outputs.isEmpty {
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: frameQueue)
            if session.canAddOutput(output) { session.addOutput(output) }
        }
        session.commitConfiguration()
    }

    /// Giro (grados horarios) que debe aplicar el PC para ver la imagen derecha.
    private func currentRotation() -> Int {
        var r: Int
        switch lastOrientation {
        case .landscapeLeft: r = 0
        case .landscapeRight: r = 180
        case .portrait: r = 90
        case .portraitUpsideDown: r = 270
        default: r = 0
        }
        if useFront { r = (r + 180) % 360 }   // la camara frontal viene girada al reves
        return r
    }

    // MARK: cuadros de video
    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard server.hasClients, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let jpeg = ciContext.jpegRepresentation(
                of: image, colorSpace: colorSpace,
                options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.8])
        else { return }
        server.publish(jpeg: jpeg, rotation: currentRotation())
    }

    // MARK: direcciones IP del telefono
    static func localIPv4Addresses() -> [String] {
        var result: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        var ptr = first
        while true {
            let ifa = ptr.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: ifa.ifa_name)
                if name.hasPrefix("en") || name.hasPrefix("bridge") {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                                   nil, 0, NI_NUMERICHOST) == 0 {
                        result.append(String(cString: host))
                    }
                }
            }
            guard let next = ifa.ifa_next else { break }
            ptr = next
        }
        return result
    }
}
