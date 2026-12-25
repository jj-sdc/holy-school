import AVFoundation
import CoreImage
import PhotosUI
import SwiftUI
import UIKit

struct TOTPQRScannerView: View {
    let onScannedSecret: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var cameraAuthorized = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    @State private var cameraDenied = AVCaptureDevice.authorizationStatus(for: .video) == .denied
        || AVCaptureDevice.authorizationStatus(for: .video) == .restricted
    @State private var isTorchOn = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if cameraAuthorized {
                    QRCodeCameraPreview(
                        isTorchOn: $isTorchOn,
                        onDetectCode: handleRawQR
                    )
                    .ignoresSafeArea()

                    // Рамка сканера
                    VStack(spacing: 18) {
                        Spacer()

                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.9), lineWidth: 2.5)
                            .frame(width: 240, height: 240)
                            .background(
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .fill(Color.white.opacity(0.05))
                            )

                        Text("Наведи на QR-код «Одноразовый код (TOTP)» на Госуслугах")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)

                        Spacer()
                    }
                    .allowsHitTesting(false)
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 52))
                            .foregroundStyle(.white.opacity(0.75))

                        Text(cameraDenied ? "Нет доступа к камере" : "Нужен доступ к камере")
                            .font(.headline)
                            .foregroundStyle(.white)

                        Text("Можно выдать доступ в настройках или просто выбрать скриншот QR из галереи ниже.")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)

                        if cameraDenied {
                            Button("Открыть настройки") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }

                VStack {
                    Spacer()

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.red.opacity(0.88), in: Capsule())
                            .padding(.bottom, 8)
                    }

                    HStack(spacing: 12) {
                        PhotosPicker(selection: $pickerItem, matching: .images) {
                            Label("Из галереи", systemImage: "photo.on.rectangle")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 12)
                                .background(.ultraThinMaterial, in: Capsule())
                        }

                        if cameraAuthorized {
                            Button {
                                isTorchOn.toggle()
                            } label: {
                                Image(systemName: isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(isTorchOn ? .yellow : .white)
                                    .frame(width: 44, height: 44)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("Сканер QR (TOTP)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .task {
                await requestCameraIfNeeded()
            }
            .onChange(of: pickerItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let raw = extractQR(from: data) {
                        handleRawQR(raw)
                    } else {
                        showError("QR-код на скрине не найден")
                    }
                    pickerItem = nil
                }
            }
        }
    }

    private func requestCameraIfNeeded() async {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined {
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            cameraAuthorized = granted
            cameraDenied = !granted
        } else {
            cameraAuthorized = (status == .authorized)
            cameraDenied = (status == .denied || status == .restricted)
        }
    }

    private func handleRawQR(_ raw: String) {
        let secret = TOTPGenerator.normalizeSecret(raw)
        guard (try? TOTPGenerator.generateCode(secret: secret)) != nil else {
            showError("Это не TOTP-ключ (нужен QR с Госуслуг)")
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onScannedSecret(secret)
        dismiss()
    }

    private func extractQR(from imageData: Data) -> String? {
        guard let ciImage = CIImage(data: imageData) else { return nil }
        let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        )
        let features = detector?.features(in: ciImage) as? [CIQRCodeFeature]
        return features?.compactMap(\.messageString).first
    }

    private func showError(_ message: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        withAnimation { errorMessage = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if errorMessage == message {
                withAnimation { errorMessage = nil }
            }
        }
    }
}

// MARK: - AVFoundation Camera Preview

private struct QRCodeCameraPreview: UIViewControllerRepresentable {
    @Binding var isTorchOn: Bool
    let onDetectCode: (String) -> Void

    func makeUIViewController(context: Context) -> CameraScannerController {
        let vc = CameraScannerController()
        vc.onDetectCode = onDetectCode
        return vc
    }

    func updateUIViewController(_ uiViewController: CameraScannerController, context: Context) {
        uiViewController.setTorch(isTorchOn)
    }
}

private final class CameraScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onDetectCode: ((String) -> Void)?

    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didEmit = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupCamera()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        didEmit = false
        if !session.isRunning {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.session.startRunning()
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        setTorch(false)
        if session.isRunning {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.session.stopRunning()
            }
        }
    }

    func setTorch(_ on: Bool) {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        try? device.lockForConfiguration()
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    }

    private func setupCamera() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            return
        }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !didEmit,
              let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = obj.stringValue,
              !value.isEmpty else {
            return
        }
        didEmit = true
        onDetectCode?(value)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.didEmit = false
        }
    }
}