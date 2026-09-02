import AVFoundation
import SwiftUI
import VisionKit

struct DocumentScannerView: UIViewControllerRepresentable {
    let onComplete: @MainActor ([Data]) -> Void
    let onCancel: @MainActor () -> Void
    let onFailure: @MainActor (Error) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onComplete: onComplete, onCancel: onCancel, onFailure: onFailure)
    }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
        let onComplete: @MainActor ([Data]) -> Void
        let onCancel: @MainActor () -> Void
        let onFailure: @MainActor (Error) -> Void

        init(
            onComplete: @escaping @MainActor ([Data]) -> Void,
            onCancel: @escaping @MainActor () -> Void,
            onFailure: @escaping @MainActor (Error) -> Void
        ) {
            self.onComplete = onComplete
            self.onCancel = onCancel
            self.onFailure = onFailure
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let pages = (0..<scan.pageCount).compactMap { scan.imageOfPage(at: $0).jpegData(compressionQuality: 0.9) }
            controller.dismiss(animated: true) { self.onComplete(pages) }
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            controller.dismiss(animated: true) { self.onCancel() }
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            controller.dismiss(animated: true) { self.onFailure(error) }
        }
    }

    static var availabilityError: ReceiptImportError? {
        guard VNDocumentCameraViewController.isSupported else { return .cameraUnavailable }
        return AVCaptureDevice.authorizationStatus(for: .video) == .denied ? .cameraPermissionDenied : nil
    }
}
