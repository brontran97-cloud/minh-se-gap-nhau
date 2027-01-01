import AVFoundation
import Combine
import SwiftUI
import UIKit

/// AVFoundation camera for the camera-first private Moments flow.
final class LiveCameraModel: NSObject, ObservableObject {
    @Published private(set) var authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published private(set) var isReady = false
    @Published private(set) var hasFlash = false
    @Published private(set) var errorMessage: String?

    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "vn.brontran.minhsegapnhau.camera")
    private let photoOutput = AVCapturePhotoOutput()
    private var activeInput: AVCaptureDeviceInput?
    private var isConfigured = false
    private var photoProcessor: PhotoCaptureProcessor?
    private var currentPosition: AVCaptureDevice.Position = .back
    @Published private(set) var flashEnabled = false

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
                    if granted {
                        self.configureAndStart()
                    } else {
                        self.errorMessage = "Bạn chưa cấp quyền camera. Có thể chọn ảnh từ thư viện."
                    }
                }
            }
        case .denied, .restricted:
            authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
            errorMessage = "Camera đang bị tắt quyền truy cập. Hãy bật quyền Camera trong Cài đặt hoặc chọn ảnh từ thư viện."
        @unknown default:
            errorMessage = "Không xác định được trạng thái camera."
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
            DispatchQueue.main.async {
                self.isReady = false
            }
        }
    }

    func toggleFlash() {
        guard hasFlash else { return }
        flashEnabled.toggle()
    }

    func switchCamera() {
        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured, let currentInput = self.activeInput else { return }
            let nextPosition: AVCaptureDevice.Position = self.currentPosition == .back ? .front : .back

            guard let device = Self.camera(position: nextPosition),
                  let nextInput = try? AVCaptureDeviceInput(device: device) else {
                DispatchQueue.main.async {
                    self.errorMessage = "Không tìm thấy camera còn lại trên thiết bị."
                }
                return
            }

            self.session.beginConfiguration()
            self.session.removeInput(currentInput)

            if self.session.canAddInput(nextInput) {
                self.session.addInput(nextInput)
                self.activeInput = nextInput
                self.currentPosition = nextPosition
            } else {
                self.session.addInput(currentInput)
            }

            self.session.commitConfiguration()

            DispatchQueue.main.async {
                self.hasFlash = device.hasFlash && nextPosition == .back
                self.flashEnabled = false
                self.errorMessage = nil
            }
        }
    }

    func capture(completion: @escaping (UIImage?) -> Void) {
        let shouldUseFlash = flashEnabled
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            let settings = AVCapturePhotoSettings()
            if self.activeInput?.device.hasFlash == true {
                settings.flashMode = shouldUseFlash ? .on : .off
            }

            let processor = PhotoCaptureProcessor { [weak self] image in
                self?.sessionQueue.async {
                    self?.photoProcessor = nil
                }
                completion(image)
            }
            self.photoProcessor = processor
            self.photoOutput.capturePhoto(with: settings, delegate: processor)
        }
    }

    private func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }

            if !self.isConfigured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo

                guard let device = Self.camera(position: .back),
                      let input = try? AVCaptureDeviceInput(device: device),
                      self.session.canAddInput(input),
                      self.session.canAddOutput(self.photoOutput) else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async {
                        self.errorMessage = "Không thể khởi tạo camera trên thiết bị này. Bạn vẫn có thể chọn ảnh từ thư viện."
                    }
                    return
                }

                self.session.addInput(input)
                self.session.addOutput(self.photoOutput)
                self.activeInput = input
                self.currentPosition = .back
                self.isConfigured = true
                self.session.commitConfiguration()
            }

            if !self.session.isRunning {
                self.session.startRunning()
            }

            let flashAvailable = self.activeInput?.device.hasFlash == true
            DispatchQueue.main.async {
                self.authorizationStatus = .authorized
                self.isReady = self.session.isRunning
                self.hasFlash = flashAvailable
                self.errorMessage = nil
            }
        }
    }

    private static func camera(position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera],
            mediaType: .video,
            position: position
        ).devices.first
    }
}

private final class PhotoCaptureProcessor: NSObject, AVCapturePhotoCaptureDelegate {
    private let completion: (UIImage?) -> Void

    init(completion: @escaping (UIImage?) -> Void) {
        self.completion = completion
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let image: UIImage?
        if error == nil, let data = photo.fileDataRepresentation() {
            image = UIImage(data: data)
        } else {
            image = nil
        }

        DispatchQueue.main.async {
            self.completion(image)
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.previewLayer.session = session
        return view
    }

    func updateUIView(_ uiView: CameraPreviewView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
    }
}

final class CameraPreviewView: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }
}
