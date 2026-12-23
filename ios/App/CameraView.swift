import AVFoundation
import SwiftUI
import VisionKit

/// A câmera do sistema. A foto vai direto para o formulário, sem passar pelo app Fotos.
struct CameraView: UIViewControllerRepresentable {
    enum Mode: Identifiable {
        case scan, photo

        var id: Self { self }
        var title: String { self == .scan ? "Escanear nota" : "Tirar foto" }
        var symbol: String { self == .scan ? "doc.viewfinder" : "camera" }

        static var available: [Mode] {
            (VNDocumentCameraViewController.isSupported ? [.scan] : [])
                + (UIImagePickerController.isSourceTypeAvailable(.camera) ? [.photo] : [])
        }
    }

    static var isBlocked: Bool {
        [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video))
    }

    let mode: Mode
    /// Recebe uma lista vazia se a pessoa cancelar.
    let finish: ([UIImage]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> UIViewController {
        switch mode {
        case .scan:
            let scanner = VNDocumentCameraViewController()
            scanner.delegate = context.coordinator
            return scanner
        case .photo:
            let camera = UIImagePickerController()
            camera.sourceType = .camera
            camera.delegate = context.coordinator
            return camera
        }
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate,
        @preconcurrency VNDocumentCameraViewControllerDelegate
    {
        private let finish: ([UIImage]) -> Void
        init(finish: @escaping ([UIImage]) -> Void) { self.finish = finish }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) { finish([info[.originalImage] as? UIImage].compactMap { $0 }) }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish([]) }

        /// Uma nota comprida pode virar mais de uma página.
        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan
        ) { finish((0..<scan.pageCount).map(scan.imageOfPage)) }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            finish([])
        }
        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFailWithError error: any Error
        ) { finish([]) }
    }
}
