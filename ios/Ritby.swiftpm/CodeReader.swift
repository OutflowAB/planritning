import SwiftUI
import VisionKit

/// The camera, looking for the code that Skannare shows on the web.
struct CodeReader: UIViewControllerRepresentable {
    static var canRead: Bool { DataScannerViewController.isSupported }

    let onFound: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let reader = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
        reader.delegate = context.coordinator
        return reader
    }

    func updateUIViewController(_ reader: DataScannerViewController, context: Context) {
        context.coordinator.onFound = onFound
        try? reader.startScanning()
    }

    static func dismantleUIViewController(_ reader: DataScannerViewController, coordinator: Coordinator) {
        reader.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onFound: onFound) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onFound: (String) -> Void
        init(onFound: @escaping (String) -> Void) { self.onFound = onFound }

        func dataScanner(_ reader: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let code) in added {
                if let text = code.payloadStringValue { onFound(text) }
            }
        }
    }
}
