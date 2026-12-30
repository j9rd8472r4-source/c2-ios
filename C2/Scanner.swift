import AVFoundation
import SwiftUI

/** Reads the code on the laptop's screen */
struct Scanner: View {
    let found: (String) -> Void
    @State private var allowed: Bool?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var body: some View {
        ZStack {
            Color.ground.ignoresSafeArea()
            if allowed == true { Camera(found: found).ignoresSafeArea() }
            VStack(spacing: 18) {
                if allowed == false {
                    Spacer()
                    Text("C2 can't use the camera").title()
                    Text("Turn it on in Settings, or scan the code with the iPhone's own Camera app.").words().foregroundStyle(Color.quiet)
                    Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }.buttonStyle(Pill(main: true))
                }
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(Pill()).background(Capsule().fill(Color.ground))
            }.multilineTextAlignment(.center).padding(24)
        }
        .task { allowed = AVCaptureDevice.default(for: .video) != nil ? await AVCaptureDevice.requestAccess(for: .video) : false }
    }
}

private struct Camera: UIViewRepresentable {
    let found: (String) -> Void
    func makeCoordinator() -> Reader { Reader(found) }
    func makeUIView(context: Context) -> Window {
        let view = Window()
        view.picture.videoGravity = .resizeAspectFill
        view.picture.session = context.coordinator.session
        context.coordinator.start()
        return view
    }
    func updateUIView(_ view: Window, context: Context) {}
    static func dismantleUIView(_ view: Window, coordinator: Reader) { coordinator.stop() }
    final class Window: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var picture: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
private final class Reader: NSObject, AVCaptureMetadataOutputObjectsDelegate {
    let session = AVCaptureSession()
    private let line = DispatchQueue(label: "c2.camera")
    private var found: ((String) -> Void)?
    init(_ f: @escaping (String) -> Void) { found = f }
    func start() {
        guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
        session.addInput(input)
        let out = AVCaptureMetadataOutput()
        guard session.canAddOutput(out) else { return }
        session.addOutput(out)
        out.setMetadataObjectsDelegate(self, queue: .main)
        out.metadataObjectTypes = [.qr]
        line.async { self.session.startRunning() }
    }
    func stop() { line.async { self.session.stopRunning() } }
    func metadataOutput(_ o: AVCaptureMetadataOutput, didOutput codes: [AVMetadataObject], from c: AVCaptureConnection) {
        guard let text = (codes.first as? AVMetadataMachineReadableCodeObject)?.stringValue, let f = found else { return }
        found = nil // once is enough
        f(text)
    }
}
