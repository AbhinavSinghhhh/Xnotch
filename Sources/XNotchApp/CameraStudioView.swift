import AppKit
import SwiftUI
@preconcurrency import AVFoundation

struct CameraStudioView: View {
    @EnvironmentObject private var camera: CameraStudioController
    @State private var mirrorPreview = true

    var body: some View {
        Form {
            Section("On-device mirror") {
                CameraPreview(
                    session: camera.captureSession,
                    mirrorPreview: mirrorPreview
                )
                .frame(height: 320)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .accessibilityLabel(camera.isActive ? "Live mirrored camera preview" : "Camera preview stopped")

                HStack(spacing: 12) {
                    Image(systemName: camera.isActive ? "video.fill" : "video.slash")
                        .foregroundStyle(camera.isActive ? Color.green : Color.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(camera.isActive ? "Mirror active" : "Mirror stopped")
                            .font(.headline)
                        Text(camera.status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if camera.isActive || camera.isStarting {
                        Button("Stop Mirror", systemImage: "stop.fill", role: .destructive) {
                            camera.stop()
                        }
                    } else {
                        Button("Start Mirror", systemImage: "video") {
                            camera.start()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                Toggle("Mirror preview", isOn: $mirrorPreview)
            }

            Section {
                Label("Frames are displayed locally by AVFoundation. XNotch does not save or transmit camera frames. Closing this screen stops capture.", systemImage: "lock.shield")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Label("Background replacement and virtual-camera output are not included.", systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Mirror")
        .padding(.horizontal, 18)
        .onDisappear {
            camera.stop()
        }
    }
}

struct MirrorPreviewPanelView: View {
    @ObservedObject var camera: CameraStudioController
    let onStop: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: camera.isActive ? "video.fill" : "video.slash")
                    .foregroundStyle(camera.isActive ? .green : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mirror")
                        .font(.headline)
                    Text(camera.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if camera.isActive || camera.isStarting {
                    Button("Stop Mirror", systemImage: "stop.fill", role: .destructive, action: onStop)
                }
                Button("Close Mirror preview", systemImage: "xmark", action: onClose)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close Mirror preview")
            }
            .padding(14)

            if let session = camera.captureSession {
                CameraPreview(session: session, mirrorPreview: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding([.horizontal, .bottom], 12)
                    .accessibilityLabel("Live mirrored camera preview")
            } else {
                ContentUnavailableView(
                    camera.isStarting ? "Starting Mirror" : "Mirror stopped",
                    systemImage: camera.isStarting ? "video" : "video.slash",
                    description: Text(camera.status)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
        }
        .padding(8)
    }
}

@MainActor
final class CameraStudioController: ObservableObject {
    @Published private(set) var captureSession: AVCaptureSession?
    @Published private(set) var isActive = false
    @Published private(set) var isStarting = false
    @Published private(set) var status = "Camera has not been started"

    private let sessionQueue = DispatchQueue(label: "dev.xnotch.camera-session", qos: .userInitiated)
    private var generation = 0

    var permissionDescription: String {
        if isActive { return "Active · on-device preview" }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return "Granted · camera inactive"
        case .denied: return "Denied in System Settings"
        case .restricted: return "Restricted by macOS"
        case .notDetermined: return "Not requested"
        @unknown default: return "Unknown"
        }
    }

    func start() {
        guard !isActive, !isStarting else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStart()
        case .notDetermined:
            generation += 1
            let requestGeneration = generation
            isStarting = true
            status = "Waiting for camera permission…"
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self, self.generation == requestGeneration else { return }
                    self.isStarting = false
                    if granted {
                        self.configureAndStart()
                    } else {
                        self.status = "Camera access was denied. Change it in System Settings."
                    }
                }
            }
        case .denied:
            status = "Camera access is denied. Change it in System Settings."
        case .restricted:
            status = "Camera access is restricted by macOS."
        @unknown default:
            status = "Camera authorization state is unavailable."
        }
    }

    func stop() {
        generation += 1
        isStarting = false
        let session = captureSession
        captureSession = nil
        isActive = false
        status = "Camera stopped"
        guard let session else { return }
        sessionQueue.async {
            session.stopRunning()
        }
    }

    private func configureAndStart() {
        generation += 1
        let startGeneration = generation
        isStarting = true
        status = "Starting local camera preview…"

        sessionQueue.async { [weak self] in
            let result: Result<AVCaptureSession, CameraStartFailure>
            do {
                guard let device = AVCaptureDevice.default(for: .video) else {
                    throw CameraStudioError.noCamera
                }
                let input = try AVCaptureDeviceInput(device: device)
                let session = AVCaptureSession()
                session.beginConfiguration()
                if session.canSetSessionPreset(.high) {
                    session.sessionPreset = .high
                }
                guard session.canAddInput(input) else {
                    session.commitConfiguration()
                    throw CameraStudioError.cannotAddInput
                }
                session.addInput(input)
                session.commitConfiguration()
                session.startRunning()
                guard session.isRunning else { throw CameraStudioError.startFailed }
                result = .success(session)
            } catch {
                result = .failure(CameraStartFailure(message: error.localizedDescription))
            }

            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == startGeneration else {
                    if case .success(let session) = result {
                        self?.sessionQueue.async { session.stopRunning() }
                    }
                    return
                }
                self.isStarting = false
                switch result {
                case .success(let session):
                    self.captureSession = session
                    self.isActive = true
                    self.status = "Preview is local. Frames are not saved."
                case .failure(let message):
                    self.isActive = false
                    self.captureSession = nil
                    self.status = "Camera could not start: \(message.message)"
                }
            }
        }
    }
}

private struct CameraStartFailure: Error {
    let message: String
}

private enum CameraStudioError: LocalizedError {
    case noCamera
    case cannotAddInput
    case startFailed

    var errorDescription: String? {
        switch self {
        case .noCamera: "No available camera was found."
        case .cannotAddInput: "The camera input is not supported by this session."
        case .startFailed: "The capture session did not start."
        }
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession?
    let mirrorPreview: Bool

    func makeNSView(context: Context) -> CapturePreviewView {
        let view = CapturePreviewView()
        view.setSession(session, mirrored: mirrorPreview)
        return view
    }

    func updateNSView(_ view: CapturePreviewView, context: Context) {
        view.setSession(session, mirrored: mirrorPreview)
    }
}

final class CapturePreviewView: NSView {
    private let captureLayer = AVCaptureVideoPreviewLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureLayer()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureLayer()
    }

    override func layout() {
        super.layout()
        captureLayer.frame = bounds
    }

    func setSession(_ session: AVCaptureSession?, mirrored: Bool) {
        captureLayer.session = session
        captureLayer.videoGravity = .resizeAspectFill
        if let connection = captureLayer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = mirrored
        }
    }

    private func configureLayer() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        captureLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(captureLayer)
    }
}
