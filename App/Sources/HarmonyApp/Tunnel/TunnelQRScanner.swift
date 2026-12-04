#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI
import Vision
import VisionKit

/// The camera, looking for a pairing QR code.
struct TunnelQRScanner: UIViewControllerRepresentable {
    var found: (String) -> Void
    /// Called with the reason when the camera could not start scanning.
    var failed: (String) -> Void

    static var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        do {
            try scanner.startScanning()
        } catch {
            // Reported after this view update, which may not change state.
            let reason = explain(error)
            Task { failed(reason) }
        }
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let found: (String) -> Void
        private var done = false

        init(found: @escaping (String) -> Void) { self.found = found }

        func dataScanner(
            _ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
            allItems: [RecognizedItem]
        ) {
            for item in addedItems {
                guard !done, case .barcode(let barcode) = item, let text = barcode.payloadStringValue,
                    let code = TunnelPairingLink.code(from: text)
                else { continue }
                done = true
                found(code)
            }
        }
    }
}
#endif
